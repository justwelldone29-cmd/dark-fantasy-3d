package org.skycompat.engine;

import android.app.AlertDialog;
import android.app.ActivityManager;
import android.app.ApplicationExitInfo;
import android.content.SharedPreferences;
import android.content.Context;
import android.app.NativeActivity;
import android.content.ContentResolver;
import android.content.res.Configuration;
import android.content.Intent;
import android.database.Cursor;
import android.graphics.Color;
import android.net.Uri;
import android.os.Bundle;
import android.os.ParcelFileDescriptor;
import android.provider.DocumentsContract;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.PopupWindow;
import android.widget.ProgressBar;
import android.os.Environment;
import java.io.File;
import android.graphics.drawable.ColorDrawable;
import android.os.Build;
import android.widget.TextView;
import android.widget.Toast;

import java.io.FileNotFoundException;
import java.io.IOException;
import java.util.Collections;
import java.util.List;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * The rendering surface, event loop and all technical probes are native C++.
 * Java provides Android's document picker and concise diagnostic controls only.
 */
public final class SkyActivity extends NativeActivity {
    // NativeActivity loads the same library for ANativeActivity_onCreate;
    // System.loadLibrary also registers it for JVM JNI method resolution.
    static { System.loadLibrary("skycompat"); }
    private static final int PICK_DATA_DIRECTORY = 4201;
    private static final int PICK_GAME_ARCHIVE = 4202;
    private static final int MODE_LOCATION = 0, MODE_TERRAIN = 1, MODE_FORMATS = 2;
    private static final String IMPORT_PREF = "imported_data_directory";
    private static final String STAGE_PREF = "import_operation_stage";
    private static final String STAGE_TIME_PREF = "import_operation_time";
    private SharedPreferences prefs;
    private volatile String recoveryStatus = "";
    private volatile String operationStage = "idle";
    private static final int MAX_DIRECTORY_ENTRIES = 4096;
    private final ExecutorService io = Executors.newSingleThreadExecutor();
    private final ExecutorService gameIo = Executors.newSingleThreadExecutor();
    private volatile boolean closing = false;
    private volatile Uri selectedTree = null;
    private volatile Map<String, Uri> selectedFiles = Collections.emptyMap();
    // These are also displayed in the diagnostics dialog; no file content is logged.
    private volatile String probeStatus = "Подготовка тестовой локации…";
    private volatile String probeMode = "location";
    private volatile String renderStatus = "Waiting for Android native surface…";
    private volatile String surfaceStatus = "Waiting for surface orientation diagnostics…";
    private volatile String dataStatus = "Select your own legal Oblivion or Skyrim Data folder to inventory it. No game files bundled.";
    private TextView status;
    private AlertDialog reportDialog;
    private PopupWindow header;
    private AlertDialog mainMenu;
    private AlertDialog progressDialog;
    private AlertDialog resultDialog;
    private boolean resumedUi;
    private Runnable deferredResult;
    private String progressTitle, progressMessage;
    private boolean progressCancellable;
    private int progressPermille=-1;
    private ProgressBar importProgress;
    private TextView progressText;
    private boolean menuShown;
    private volatile boolean importing;
    private volatile boolean preparingImported;
    private volatile boolean importCancelled;
    private volatile String importedReport = "Игра ещё не импортирована.";
    private boolean started;
    private boolean pickerPending;
    private volatile String dataInventory = "";
    private volatile boolean indexing;

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);  // Loads ANativeActivity_onCreate from libskycompat.so.
        getWindow().getDecorView().setSystemUiVisibility(
                View.SYSTEM_UI_FLAG_FULLSCREEN | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION |
                View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY | View.SYSTEM_UI_FLAG_LAYOUT_STABLE |
                View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION);
        setTitle("Sky Compatibility M4.1 — Oblivion / Skyrim");
        prefs=getPreferences(MODE_PRIVATE);
        operationStage=prefs.getString(STAGE_PREF,"idle");
        if ("preview-preparing".equals(operationStage)||"display-requested".equals(operationStage)||"archive-importing".equals(operationStage)) {
            recoveryStatus="Предыдущая операция не была завершена: "+operationStage+". Сохранённые импорты не удаляются. Откройте данные или быстрый каталог из меню; автоматического повторного импорта нет.";
        }
        if (prefs.getString(IMPORT_PREF,null)!=null) importedReport="Есть сохранённый путь импорта. Открыть через меню; повторная распаковка не требуется.";
        if (Build.VERSION.SDK_INT>=30) {
            try {
                ActivityManager manager=(ActivityManager)getSystemService(Context.ACTIVITY_SERVICE);
                List<ApplicationExitInfo> exits=manager.getHistoricalProcessExitReasons(getPackageName(),0,1);
                if(!exits.isEmpty()) {
                    ApplicationExitInfo exit=exits.get(0);int reason=exit.getReason();
                    if(exit.getTimestamp()>=prefs.getLong(STAGE_TIME_PREF,0L)&&(reason==ApplicationExitInfo.REASON_CRASH||reason==ApplicationExitInfo.REASON_CRASH_NATIVE||reason==ApplicationExitInfo.REASON_LOW_MEMORY||reason==ApplicationExitInfo.REASON_ANR))
                        recoveryStatus += "\nПоследнее завершение процесса (Android): "+exitReason(reason)+".";
                }
            } catch(RuntimeException ignored) { /* API unavailable on some devices. */ }
        }
        final View decor=getWindow().getDecorView();
        decor.addOnLayoutChangeListener(new View.OnLayoutChangeListener() {
            @Override public void onLayoutChange(View view,int l,int t,int r,int b,int oldL,int oldT,int oldR,int oldB) { publishUiViewport(); }
        });
        decor.post(new Runnable() { @Override public void run() { publishUiViewport(); } });
        String saved = getPreferences(MODE_PRIVATE).getString("selected_tree_uri", null);
        if (saved != null) {
            Uri uri = Uri.parse(saved);
            boolean granted = false;
            for (android.content.UriPermission permission : getContentResolver().getPersistedUriPermissions()) {
                if (permission.isReadPermission() && uri.equals(permission.getUri())) { granted = true; break; }
            }
            if (granted && DocumentsContract.isTreeUri(uri)) {
                selectedTree = uri;
                inspectSelection(uri, true, false);
            } else {
                getPreferences(MODE_PRIVATE).edit().remove("selected_tree_uri").apply();
            }
        }
        refreshStatus();
        
    }

    private static String exitReason(int reason) {
        switch(reason) {
            case ApplicationExitInfo.REASON_CRASH: return "Java crash";
            case ApplicationExitInfo.REASON_CRASH_NATIVE: return "Native crash";
            case ApplicationExitInfo.REASON_LOW_MEMORY: return "Low memory";
            case ApplicationExitInfo.REASON_ANR: return "ANR";
            default: return "reason "+reason;
        }
    }
    private void saveStage(String stage) {
        operationStage=stage;
        if (prefs!=null) prefs.edit().putString(STAGE_PREF,stage).putLong(STAGE_TIME_PREF,System.currentTimeMillis()).commit();
        android.util.Log.i("SkyCompat","Operation stage: "+stage);
    }
    private boolean canPresentUi() {
        return !closing && started && resumedUi && !isFinishing() && !isDestroyed() && getWindow().getDecorView().getWindowToken()!=null;
    }
    private void safeDismiss(AlertDialog dialog) {
        if(dialog!=null)try{dialog.dismiss();}catch(RuntimeException ignored){}
    }
    private AlertDialog safeShow(AlertDialog.Builder builder) {
        if(!canPresentUi())return null;
        try{return builder.show();}catch(RuntimeException invalidWindow){android.util.Log.w("SkyCompat","Dialog window unavailable; operation state preserved");return null;}
    }
    private void resultWhenVisible(Runnable result) {
        if(closing||isFinishing())return;
        if(canPresentUi())result.run();else deferredResult=result;
    }
    private void resumeDialogs() {
        if(!canPresentUi())return;
        if(deferredResult!=null){Runnable result=deferredResult;deferredResult=null;result.run();return;}
        if((importing||preparingImported)&&progressTitle!=null&&progressDialog==null)createGameProgress();
        if(!menuShown&&!importing&&!preparingImported&&!pickerPending){menuShown=true;showMainMenu();}
    }
    private void installHeader() {
        if (closing || !started || isFinishing() || (header != null && header.isShowing())) return;
        final View decor = getWindow().getDecorView();
        if (!decor.isAttachedToWindow() || decor.getWindowToken() == null) return;
        final int dp = Math.max(1, Math.round(44 * getResources().getDisplayMetrics().density));
        LinearLayout panel = new LinearLayout(this);
        panel.setOrientation(LinearLayout.VERTICAL);
        panel.setBackgroundColor(Color.argb(205, 14, 21, 33));
        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        Button menu = new Button(this); menu.setText("МЕНЮ");
        menu.setTextSize(12);
        menu.setOnClickListener(new View.OnClickListener() { @Override public void onClick(View v) { showMainMenu(); } });
        Button report = new Button(this); report.setText("ОТЧЁТ");
        report.setTextSize(12);
        report.setOnClickListener(new View.OnClickListener() { @Override public void onClick(View v) { showReportDialog(); } });
        Button reset = new Button(this); reset.setText("СБРОС");
        reset.setTextSize(12);
        reset.setOnClickListener(new View.OnClickListener() { @Override public void onClick(View v) { nativeResetCamera(); } });
        Button pick = new Button(this); pick.setText("ИМПОРТ ZIP/RAR");
        pick.setTextSize(12);
        pick.setOnClickListener(new View.OnClickListener() { @Override public void onClick(View v) { selectGameArchive(); } });
        row.addView(menu, new LinearLayout.LayoutParams(0, dp, 1));
        row.addView(report, new LinearLayout.LayoutParams(0, dp, 1));
        row.addView(reset, new LinearLayout.LayoutParams(0, dp, 1));
        row.addView(pick, new LinearLayout.LayoutParams(0, dp, 1));
        panel.addView(row);
        status = new TextView(this);
        status.setTextColor(Color.WHITE);
        status.setTextSize(11);
        status.setMaxLines(3);
        status.setPadding(12, 2, 12, 4);
        panel.addView(status, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        // A NativeActivity owns the main render surface. An app-attached popup
        // has its own Java window layer, unlike an addContentView header that
        // can be hidden behind the native surface. It never requests focus or
        // system-overlay permissions; touches outside are sent to native input.
        try {
            header = new PopupWindow(panel, ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT, false);
            header.setBackgroundDrawable(new ColorDrawable(Color.TRANSPARENT));
            header.setOutsideTouchable(false);
            header.setTouchable(true);
            header.setFocusable(false);
            header.setInputMethodMode(PopupWindow.INPUT_METHOD_NOT_NEEDED);
            if (Build.VERSION.SDK_INT >= 29) header.setTouchModal(false);
            header.setElevation(4 * getResources().getDisplayMetrics().density);
            header.setAnimationStyle(0);
            header.showAtLocation(decor, Gravity.TOP | Gravity.START, 0, 0);
            refreshStatus();
        } catch (RuntimeException unavailable) {
            header = null; status = null;
            android.util.Log.w("SkyCompat", "App header unavailable; native header taps enabled");
        }
    }

    /** The Java decor dimensions are logical Android pixels, not Vulkan image dimensions. */
    private void publishUiViewport() {
        if (closing || isFinishing()) return;
        final View decor=getWindow().getDecorView();
        int width=decor.getWidth(),height=decor.getHeight();
        if (width<=0 || height<=0) return; // Real layout will publish later.
        nativeSetUiViewport(width,height,getWindowManager().getDefaultDisplay().getRotation());
    }
    @Override public void onConfigurationChanged(Configuration configuration) {
        super.onConfigurationChanged(configuration); // NativeActivity notifies app_glue too.
        getWindow().getDecorView().post(new Runnable() { @Override public void run() { publishUiViewport(); } });
    }
    @Override protected void onStart() {
        super.onStart();
        started = true;
        getWindow().getDecorView().post(new Runnable() { @Override public void run() {
                publishUiViewport();
                installHeader();
                resumeDialogs();
            } });
    }
    @Override protected void onResume() {
        super.onResume(); resumedUi=true;
        getWindow().getDecorView().post(new Runnable(){@Override public void run(){publishUiViewport();installHeader();resumeDialogs();}});
    }
    @Override protected void onPause() { resumedUi=false; super.onPause(); }
    @Override public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (hasFocus && started && !closing) {
            getWindow().getDecorView().post(new Runnable() { @Override public void run() {
                publishUiViewport();
                installHeader();
                resumeDialogs();
            } });
        }
    }
    private void dismissHeader() {
        if (header != null) try { header.dismiss(); } catch(RuntimeException ignored) {}
        header = null; status = null;
    }
    @Override protected void onStop() {
        started = false;
        dismissHeader();
        // No Activity-attached windows may outlive their window token.
        safeDismiss(progressDialog);progressDialog=null;importProgress=null;progressText=null;
        safeDismiss(mainMenu);mainMenu=null;
        safeDismiss(reportDialog);reportDialog=null;
        // Keep the result's underlying saved path/report and native frame until
        // the user explicitly chooses to open it again after returning.
        safeDismiss(resultDialog);resultDialog=null;
        super.onStop();
    }
    private boolean isThirdPerson() { return "location".equals(probeMode) || "imported_walk".equals(probeMode); }
    private String modeLabel() {
        switch (probeMode) {
            case "location": return "Техническая локация TES IV (не оригинальная игра)";
            case "terrain": return "Тестовый рельеф TES V";
            case "formats": return "Тест форматов";
            case "imported": case "imported_walk": return "Импортированная ячейка (частичная совместимость)";
            default: return "Диагностика движка";
        }
    }
    private void refreshStatus() {
        if (closing || status == null) return;
        String controls = isThirdPerson() ? "Слева движение/бег • Справа камера" :
                ("formats".equals(probeMode) ? "Слева движение • Справа обзор" : "Слева панорама • Справа орбита • Щипок: масштаб");
        status.setText(modeLabel() + " | " + shortLine(renderStatus) + "\n" + controls + "\n" + shortLine(probeStatus));
    }
    private static String shortLine(String s) {
        if (s == null) return "";
        int p = s.indexOf('\n');
        String line = p >= 0 ? s.substring(0,p) : s;
        return line.length() > 150 ? line.substring(0,147) + "…" : line;
    }
    /** Called by native worker thread using JNI; never touches views there. */
    public void updateProbeStatus(String value) {
        probeStatus = value == null ? "Probe returned no status" : value;
        runOnUiThread(new Runnable() { @Override public void run() { refreshStatus(); } });
    }
    public void updateProbeMode(String value) {
        probeMode = value == null ? "formats" : value;
        runOnUiThread(new Runnable() { @Override public void run() { refreshStatus(); } });
    }
    public void updateRendererStatus(String value) {
        renderStatus = value == null ? "Renderer status unavailable" : value;
        if("display-requested".equals(operationStage)&&renderStatus.contains("frame(s) presented / imported")) {
            operationStage="preview-presented";
            if(prefs!=null)prefs.edit().putString(STAGE_PREF,operationStage).putLong(STAGE_TIME_PREF,System.currentTimeMillis()).apply();
        }
        runOnUiThread(new Runnable() { @Override public void run() { refreshStatus(); } });
    }
    public void updateSurfaceStatus(String value) {
        surfaceStatus = value == null ? "Surface diagnostics unavailable" : value;
    }
    public void showReportDialog() {
        runOnUiThread(new Runnable() { @Override public void run() {
            if (!canPresentUi() || (reportDialog != null && reportDialog.isShowing())) return;
            String summary = "Режим: " + modeLabel() + "\n" + renderStatus + "\n" + surfaceStatus + "\n\n" + probeStatus + "\n\n" + importedReport + "\n\n" + dataStatus + "\n\n" + recoveryStatus + "\nЭтап: " + operationStage +
                    "\n\nЭто движок частичной совместимости, не полноценный запуск Oblivion/Skyrim. Тестовая локация и импортированные данные отображаются раздельно.";
            reportDialog = safeShow(new AlertDialog.Builder(SkyActivity.this).setTitle("Диагностика движка M4.1")
                    .setMessage(summary).setPositiveButton("Закрыть", null)
                    .setNeutralButton("Папка Data", new android.content.DialogInterface.OnClickListener() {
                        @Override public void onClick(android.content.DialogInterface dialog, int which) {
                            selectDataDirectory();
                        }
                    }).setNegativeButton("Индекс Data", new android.content.DialogInterface.OnClickListener() {
                        @Override public void onClick(android.content.DialogInterface dialog, int which) {
                            indexSelectedData();
                        }
                    }));
        } });
    }
    public void showMainMenu() {
        runOnUiThread(new Runnable() { @Override public void run() {
            if (!canPresentUi() || importing || preparingImported || pickerPending ||
                    (mainMenu != null && mainMenu.isShowing())) return;
            final String[] items = {"Тестовая локация TES IV — бег от третьего лица", "Импортировать ZIP или RAR игры", "Открыть импортированные данные", "Тест рельефа TES V (M2)", "Диагностика форматов (M1)", "Выбрать отдельную папку Data", "Отчёт двигателя", "Каталог сохранённых файлов (без индексации)"};
            mainMenu = safeShow(new AlertDialog.Builder(SkyActivity.this).setTitle("Sky Compatibility M4.1: Oblivion / Skyrim")
                    .setItems(items, new android.content.DialogInterface.OnClickListener() { @Override public void onClick(android.content.DialogInterface dialog,int choice) {
                        switch (choice) {
                            case 0: nativeSelectMode(MODE_LOCATION); break;
                            case 1: selectGameArchive(); break;
                            case 2: openImportedData(); break;
                            case 3: nativeSelectMode(MODE_TERRAIN); break;
                            case 4: nativeSelectMode(MODE_FORMATS); break;
                            case 5: selectDataDirectory(); break;
                            case 6: showReportDialog(); break;
                            case 7: chooseImportedData(false); break;
                            default: break;
                        }
                    } }).setNegativeButton("Назад", null));
        } });
    }
    /** Select a single user-owned full game ZIP or RAR. The app extracts only supported Data files. */
    public void selectGameArchive() {
        runOnUiThread(new Runnable() { @Override public void run() {
            if (!canPresentUi() || importing || preparingImported || pickerPending) return;
            resultDialog=safeShow(new AlertDialog.Builder(SkyActivity.this).setTitle("Импорт ZIP/RAR игры")
                    .setMessage("Выберите ZIP или RAR вашей легальной копии классического Oblivion либо Skyrim (можно целиком, с папками). Поддержка зависит от распознаваемого формата архива; архив должен быть локальным, без пароля и отдельных томов. Движок извлечёт только Data в хранилище приложения. EXE/DLL не запускаются и не импортируются. Для распаковки нужно свободное место. Полный запуск игр пока не поддерживается.")
                    .setNegativeButton("Отмена", null).setPositiveButton("Выбрать архив", new android.content.DialogInterface.OnClickListener() { @Override public void onClick(android.content.DialogInterface d,int w) {
                        Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
                        intent.addCategory(Intent.CATEGORY_OPENABLE);
                        intent.setType("*/*"); // Some providers label archives application/octet-stream.
                        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                        try { pickerPending = true; startActivityForResult(intent, PICK_GAME_ARCHIVE); }
                        catch (RuntimeException unavailable) { pickerPending = false; showMessage("Импорт архива", "Системный выбор файла недоступен."); }
                    } }));
        } });
    }
    private File importRoot() throws IOException {
        // App-specific external storage has room for multi-GB games and needs no broad-storage grant.
        File base = getExternalFilesDir(null);
        if (base == null || !Environment.MEDIA_MOUNTED.equals(Environment.getExternalStorageState(base))) base = getFilesDir();
        File root = new File(base, "skyrim_imports").getCanonicalFile();
        if (!root.isDirectory() && !root.mkdirs()) throw new IOException("Не удалось подготовить хранилище.");
        return root;
    }
    private List<File> importRoots() {
        List<File> roots=new ArrayList<>();roots.add(new File(getFilesDir(),"skyrim_imports"));
        File external=getExternalFilesDir(null);if(external!=null)roots.add(new File(external,"skyrim_imports"));
        return roots;
    }
    private ImportCatalog.Candidate checkedCandidate(String path) throws IOException {
        if(path==null||path.isEmpty()) throw new IOException("Сначала импортируйте архив игры.");
        File chosen=new File(path);
        for(File root:importRoots()) {ImportCatalog.Candidate candidate=ImportCatalog.inspect(root,chosen);if(candidate!=null)return candidate;}
        throw new IOException("Импортированные данные не найдены в хранилище приложения.");
    }
    private String checkedImportedPath(String path) throws IOException {
        File chosen=new File(path).getCanonicalFile(),parent=chosen.getParentFile();
        if(parent!=null&&parent.getParentFile()!=null&&"Data".equals(chosen.getName())&&parent.getName().matches("import-[A-Za-z0-9]{6}")&&chosen.isDirectory()) {
            for(File root:importRoots())if(parent.getParentFile().equals(root.getCanonicalFile()))return chosen.getPath();
        }
        throw new IOException("Неверный путь сохранённого импорта.");
    }
    private void showMessage(String title,String detail) {
        resultWhenVisible(new Runnable(){@Override public void run(){resultDialog=safeShow(new AlertDialog.Builder(SkyActivity.this).setTitle(title).setMessage(detail).setPositiveButton("Закрыть",null));}});
    }
    private void showGameProgress(String title,String initial,boolean cancellable) {
        progressTitle=title;progressMessage=initial;progressCancellable=cancellable;progressPermille=-1;createGameProgress();
    }
    private void createGameProgress() {
        if(!canPresentUi()||progressTitle==null||progressDialog!=null)return;
        LinearLayout panel=new LinearLayout(this);panel.setOrientation(LinearLayout.VERTICAL);
        int pad=Math.round(20*getResources().getDisplayMetrics().density);panel.setPadding(pad,pad,pad,pad);
        progressText=new TextView(this);progressText.setText(progressMessage);
        importProgress=new ProgressBar(this,null,android.R.attr.progressBarStyleHorizontal);
        importProgress.setIndeterminate(progressPermille<0);importProgress.setMax(1000);if(progressPermille>=0)importProgress.setProgress(progressPermille);
        panel.addView(progressText);panel.addView(importProgress,new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT,ViewGroup.LayoutParams.WRAP_CONTENT));
        AlertDialog.Builder builder=new AlertDialog.Builder(this).setTitle(progressTitle).setView(panel).setCancelable(false);
        if(progressCancellable)builder.setNegativeButton("Отмена",null);
        progressDialog=safeShow(builder);
        if(progressDialog!=null&&progressCancellable)progressDialog.getButton(AlertDialog.BUTTON_NEGATIVE).setOnClickListener(new View.OnClickListener(){@Override public void onClick(View v){
            importCancelled=true;progressMessage="Остановка импорта и очистка временных файлов…";
            if(progressText!=null)progressText.setText(progressMessage);v.setEnabled(false);
        }});
    }
    private void endGameProgress() {
        safeDismiss(progressDialog);progressDialog=null;importProgress=null;progressText=null;progressTitle=null;progressMessage=null;progressPermille=-1;
    }
    /** JNI callback on importer thread. Native extraction stops on false. */
    public boolean onArchiveProgress(long bytesDone,long bytesTotal,int filesDone,int filesTotal) {
        if(closing||importCancelled)return false;
        runOnUiThread(new Runnable(){@Override public void run(){
            if(closing||importCancelled||!importing)return;
            progressMessage=String.format(Locale.getDefault(),"%d / %d файлов; %.1f / %.1f МиБ",filesDone,filesTotal,bytesDone/1048576.0,bytesTotal/1048576.0);
            progressPermille=bytesTotal>0?(int)Math.max(0,Math.min(1000,(double)bytesDone/bytesTotal*1000)):-1;
            if(progressText!=null)progressText.setText(progressMessage);
            if(importProgress!=null){importProgress.setIndeterminate(progressPermille<0);if(progressPermille>=0)importProgress.setProgress(progressPermille);}
        }});return !closing&&!importCancelled;
    }
    public boolean isArchiveCancelled(){return closing||importCancelled||Thread.currentThread().isInterrupted();}
    /** Real importer phase, not a percent-complete estimate. */
    public void onPreviewPhase(String phase) {
        if(closing)return;
        runOnUiThread(new Runnable(){@Override public void run(){
            if(closing||!preparingImported)return;
            progressMessage=phase==null?"Подготовка ячейки…":phase;
            if(progressText!=null)progressText.setText(progressMessage);
        }});
    }
    private void importGameArchive(Uri uri) {
        if(closing||importing||preparingImported)return;
        importing=true;importCancelled=false;
        showGameProgress("Импорт архива игры","Проверяем архив и свободное место…",true);
        gameIo.execute(new Runnable(){@Override public void run(){
            saveStage("archive-importing");String[] result;
            try {
                File root=importRoot();
                try(ParcelFileDescriptor descriptor=getContentResolver().openFileDescriptor(uri,"r")) {
                    if(descriptor==null)throw new IOException("Архив недоступен.");
                    result=nativeImportGameArchive(descriptor.getFd(),root.getPath());
                }
                if(result==null||result.length!=3)throw new IOException("Некорректный результат импорта.");
                if("ok".equals(result[0]))result[1]=checkedImportedPath(result[1]);
            }catch(Exception|OutOfMemoryError failure){result=new String[]{"error","","Импорт не завершён. Выберите локальный ZIP/RAR и проверьте свободное место."};}
            final String[] finished=result;
            if("ok".equals(finished[0])) {
                // Synchronous persistence before result dialog or optional preview;
                // completed directories remain discoverable if process exits here.
                boolean saved=prefs.edit().putString(IMPORT_PREF,finished[1]).putString(STAGE_PREF,"committed").putLong(STAGE_TIME_PREF,System.currentTimeMillis()).commit();
                operationStage="committed";if(!saved)finished[2]+="\nПуть не удалось записать, но каталог сохранён и доступен через поиск импортов.";
                android.util.Log.i("SkyCompat","Archive committed and saved preference: "+saved);
            }else saveStage("import-ended-with-error");
            runOnUiThread(new Runnable(){@Override public void run(){
                importing=false;if(closing||isFinishing())return;endGameProgress();importedReport=finished[2];refreshStatus();
                resultWhenVisible(new Runnable(){@Override public void run(){
                    if("ok".equals(finished[0]))resultDialog=safeShow(new AlertDialog.Builder(SkyActivity.this).setTitle("Данные извлечены и сохранены")
                        .setMessage(importedReport+"\n\nТеперь можно попробовать поддерживаемую ячейку. Повторно распаковывать архив не нужно.")
                        .setNegativeButton("Позже",null).setNeutralButton("Каталог",new android.content.DialogInterface.OnClickListener(){@Override public void onClick(android.content.DialogInterface d,int w){chooseImportedData(false);}})
                        .setPositiveButton("Открыть данные",new android.content.DialogInterface.OnClickListener(){@Override public void onClick(android.content.DialogInterface d,int w){openImportedData();}}));
                    else showMessage("Импорт не завершён",importedReport);
                }});
            }});
        }});
    }
    private void openImportedData(){chooseImportedData(true);}
    private void chooseImportedData(boolean preview) {
        if(closing||importing||preparingImported)return;
        preparingImported=true;showGameProgress("Сохранённые данные","Проверяем сохранённые импорты…",false);
        gameIo.execute(new Runnable(){@Override public void run(){
            ImportCatalog.Candidate saved=null;
            try{saved=checkedCandidate(prefs.getString(IMPORT_PREF,null));}catch(IOException|RuntimeException ignored){}
            final ImportCatalog.Candidate preferred=saved;
            // Fast path: existing valid preference directly enters explicit preview.
            final List<ImportCatalog.Candidate> found=preview&&preferred!=null?Collections.singletonList(preferred):ImportCatalog.discover(importRoots());
            runOnUiThread(new Runnable(){@Override public void run(){
                preparingImported=false;if(closing||isFinishing())return;endGameProgress();
                resultWhenVisible(new Runnable(){@Override public void run(){
                    if(found.isEmpty()){showMessage("Импортированные данные","Сохранённых завершённых импортов не найдено. Проверьте хранилище приложения; только затем выбирайте ZIP/RAR.");return;}
                    if(found.size()==1){openCandidate(found.get(0),preview);return;}
                    String[] labels=new String[found.size()];for(int i=0;i<found.size();++i)labels[i]=found.get(i).label()+(preferred!=null&&found.get(i).data.equals(preferred.data)?" (выбран)":"");
                    resultDialog=safeShow(new AlertDialog.Builder(SkyActivity.this).setTitle("Выберите сохранённый импорт")
                        .setItems(labels,new android.content.DialogInterface.OnClickListener(){@Override public void onClick(android.content.DialogInterface d,int which){openCandidate(found.get(which),preview);}}).setNegativeButton("Отмена",null));
                }});
            }});
        }});
    }
    private void openCandidate(ImportCatalog.Candidate candidate,boolean preview) {
        prefs.edit().putString(IMPORT_PREF,candidate.data.getPath()).commit();
        if(!preview) {
            resultDialog=safeShow(new AlertDialog.Builder(this).setTitle("Каталог сохранённых данных")
                .setMessage(candidate.report()).setNegativeButton("Закрыть",null)
                .setPositiveButton("Открыть данные",new android.content.DialogInterface.OnClickListener(){@Override public void onClick(android.content.DialogInterface d,int w){prepareImportedPreview(candidate);}}));return;
        }
        prepareImportedPreview(candidate);
    }
    private void prepareImportedPreview(ImportCatalog.Candidate candidate) {
        if(closing||importing||preparingImported)return;
        preparingImported=true;showGameProgress("Реальные данные игры","Подготавливаем ограниченный предпросмотр ячейки…",false);
        gameIo.execute(new Runnable(){@Override public void run(){
            saveStage("preview-preparing");String[] indexed;
            try {
                ActivityManager mgr=(ActivityManager)getSystemService(Context.ACTIVITY_SERVICE);
                ActivityManager.MemoryInfo memory=new ActivityManager.MemoryInfo();mgr.getMemoryInfo(memory);
                if(memory.lowMemory||memory.availMem<256L*1024*1024)indexed=new String[]{"error","Недостаточно свободной оперативной памяти для предпросмотра. Данные сохранены; закройте другие приложения и попробуйте снова."};
                else indexed=nativePrepareImportedData(candidate.data.getPath());
            } catch(Exception|OutOfMemoryError failure) { indexed=new String[]{"error","Предпросмотр не завершён. Сохранённые файлы доступны в каталоге."}; }
            if(indexed==null||indexed.length!=2)indexed=new String[]{"error","Не удалось проиндексировать импортированные данные."};
            final String[] result=indexed;saveStage("ready".equals(result[0])?"preview-ready":"preview-ended");
            runOnUiThread(new Runnable(){@Override public void run(){
                preparingImported=false;if(closing||isFinishing())return;endGameProgress();importedReport=result[1];refreshStatus();
                resultWhenVisible(new Runnable(){@Override public void run(){
                    AlertDialog.Builder builder=new AlertDialog.Builder(SkyActivity.this).setTitle("Отчёт по реальным данным игры")
                        .setMessage(importedReport+"\n\nФайлы сохранены, повторная распаковка не нужна.")
                        .setNegativeButton("Закрыть",new android.content.DialogInterface.OnClickListener(){@Override public void onClick(android.content.DialogInterface d,int w){nativeDiscardPreparedData();}})
                        .setNeutralButton("Каталог",new android.content.DialogInterface.OnClickListener(){@Override public void onClick(android.content.DialogInterface d,int w){nativeDiscardPreparedData();openCandidate(candidate,false);}});
                    if("ready".equals(result[0]))builder.setPositiveButton("Показать ячейку",new android.content.DialogInterface.OnClickListener(){@Override public void onClick(android.content.DialogInterface d,int w){saveStage("display-requested");nativeShowImportedData();}});
                    resultDialog=safeShow(builder);if(resultDialog!=null)resultDialog.setOnCancelListener(new android.content.DialogInterface.OnCancelListener(){@Override public void onCancel(android.content.DialogInterface d){nativeDiscardPreparedData();}});
                }});
            }});
        }});
    }
    public void selectDataDirectory() {
        runOnUiThread(new Runnable() { @Override public void run() {
            if (closing || isFinishing() || pickerPending || importing || preparingImported) return;
            Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE);
            intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION);
            try {
                pickerPending = true;
                startActivityForResult(intent, PICK_DATA_DIRECTORY);
            } catch (RuntimeException error) {
                pickerPending = false;
                dataStatus = "Document picker unavailable on this device.";
                refreshStatus();
                Toast.makeText(SkyActivity.this, dataStatus, Toast.LENGTH_LONG).show();
            }
        } });
    }
    @Override protected void onActivityResult(int requestCode, int resultCode, Intent response) {
        super.onActivityResult(requestCode, resultCode, response);
        if (requestCode == PICK_GAME_ARCHIVE) {
            pickerPending = false;
            if (!closing && resultCode == RESULT_OK && response != null && response.getData() != null && "content".equals(response.getData().getScheme())) importGameArchive(response.getData());
            return;
        }
        if (requestCode != PICK_DATA_DIRECTORY) return;
        pickerPending = false;
        if (resultCode != RESULT_OK || response == null || closing) return;
        Uri uri = response.getData();
        if (uri == null || !"content".equals(uri.getScheme()) || !DocumentsContract.isTreeUri(uri)) {
            dataStatus = "Provider did not return a readable document tree.";
            refreshStatus(); return;
        }
        // Release a previously retained grant when replacing that folder. Do not retain
        // access to unrelated folders or attempt to infer any provider filesystem path.
        Uri previous = selectedTree;
        if (previous != null && !previous.equals(uri)) {
            try {
                getContentResolver().releasePersistableUriPermission(previous, Intent.FLAG_GRANT_READ_URI_PERMISSION);
            } catch (SecurityException notPersisted) { /* Session-only grant, nothing to release. */ }
        }
        getPreferences(MODE_PRIVATE).edit().remove("selected_tree_uri").apply();
        boolean persisted = false;
        try {
            final int grants = response.getFlags() & Intent.FLAG_GRANT_READ_URI_PERMISSION;
            if (grants != 0) {
                getContentResolver().takePersistableUriPermission(uri, grants);
                getPreferences(MODE_PRIVATE).edit().putString("selected_tree_uri", uri.toString()).apply();
                persisted = true;
            }
        } catch (SecurityException unavailable) {
            // Some document providers only support temporary per-activity grants.
            getPreferences(MODE_PRIVATE).edit().remove("selected_tree_uri").apply();
        }
        selectedFiles = Collections.emptyMap();
        selectedTree = uri;
        dataInventory = "";
        indexing = false;
        inspectSelection(uri, persisted, true);
    }
    private void inspectSelection(Uri tree, boolean persisted, boolean indexAfterSelection) {
        if (closing) return;
        dataStatus = "Reading selected folder metadata (not game content)…";
        refreshStatus();
        io.execute(new Runnable() { @Override public void run() {
            final Map<String, Uri> files = new HashMap<>();
            String result;
            try {
                ContentResolver resolver = getContentResolver();
                String document = DocumentsContract.getTreeDocumentId(tree);
                Uri children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, document);
                String[] projection = {DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                        DocumentsContract.Document.COLUMN_DISPLAY_NAME, DocumentsContract.Document.COLUMN_MIME_TYPE};
                int plugins = 0, archives = 0, nif = 0, dds = 0, pex = 0, dirs = 0, count = 0;
                boolean skyrimMaster = false, oblivionMaster = false, truncated = false;
                try (Cursor cursor = resolver.query(children, projection, null, null, null)) {
                    if (cursor == null) throw new IOException("No directory listing");
                    while (cursor.moveToNext()) {
                        if (Thread.currentThread().isInterrupted() || closing || !tree.equals(selectedTree)) return;
                        if (count++ >= MAX_DIRECTORY_ENTRIES) { truncated = true; break; }
                        String id = cursor.getString(0), name = cursor.getString(1), mime = cursor.getString(2);
                        if (name == null || id == null) continue;
                        if (DocumentsContract.Document.MIME_TYPE_DIR.equals(mime)) { dirs++; continue; }
                        if (name.isEmpty() || name.contains("/") || name.contains("\\") || name.equals("..") || name.equals(".")) continue;
                        String lower = name.toLowerCase(Locale.ROOT);
                        if (lower.endsWith(".esm") || lower.endsWith(".esp") || lower.endsWith(".esl")) plugins++;
                        if (lower.endsWith(".bsa")) archives++;
                        if (lower.endsWith(".nif")) nif++;
                        if (lower.endsWith(".dds")) dds++;
                        if (lower.endsWith(".pex")) pex++;
                        if (lower.equals("skyrim.esm")) skyrimMaster = true;
                        if (lower.equals("oblivion.esm")) oblivionMaster = true;
                        Uri child = DocumentsContract.buildDocumentUriUsingTree(tree, id);
                        // Duplicate display names are ambiguous. Remove rather than choose one.
                        if (files.containsKey(name)) files.put(name, null); else files.put(name, child);
                    }
                }
                result = "Data folder: plugins " + plugins + ", BSA " + archives + ", NIF " + nif + ", DDS " + dds + ", PEX " + pex +
                        ", subfolders " + dirs + "; Oblivion.esm " + (oblivionMaster ? "found" : "not found") + "; Skyrim.esm " + (skyrimMaster ? "found" : "not found") + ". " +
                        (truncated ? "Listing capped. " : "") + (persisted ? "Read grant retained. " : "Session read grant only. ") +
                        "Top-level metadata; not full Data import.";
            } catch (Exception failure) {
                files.clear();
                result = "Selected folder could not be enumerated; choose a readable Data folder. No files imported.";
            }
            final String message = result;
            runOnUiThread(new Runnable() { @Override public void run() {
                if (closing || !tree.equals(selectedTree)) return;
                selectedFiles = Collections.unmodifiableMap(new HashMap<>(files));
                dataInventory = message;
                dataStatus = message;
                refreshStatus();
                Toast.makeText(SkyActivity.this, shortLine(message), Toast.LENGTH_LONG).show();
                if (indexAfterSelection && !files.isEmpty()) indexSelectedData();
            } });
        } });
    }
    /**
     * Read-only FD boundary: exact, uniquely enumerated top-level document name.
     * The caller must close the detached FD. M2 uses the same opener for bounded
     * native metadata indexing; full world import still needs a DataProvider.
     */
    public int openSelectedTopLevelFile(String name) throws IOException {
        if (name == null || closing) throw new FileNotFoundException("Not selected");
        return openSelectedFile(selectedFiles, name);
    }
    private int openSelectedFile(Map<String, Uri> files, String name) throws IOException {
        if (name == null || closing) throw new FileNotFoundException("Not selected");
        Uri uri = files.get(name);
        if (uri == null) throw new FileNotFoundException("Not a uniquely selected document");
        try (ParcelFileDescriptor descriptor = getContentResolver().openFileDescriptor(uri, "r")) {
            if (descriptor == null) throw new FileNotFoundException("Document unavailable");
            return descriptor.detachFd();
        }
    }
    // Index only the unique recognized master and one deterministic BSA from a selected
    // folder on the I/O worker; never block renderer or UI on a document provider.
    public void indexSelectedData() {
        if (closing || indexing) return;
        final Uri tree = selectedTree;
        if (tree == null || selectedFiles.isEmpty()) {
            Toast.makeText(this, "Select a readable Data folder first.", Toast.LENGTH_SHORT).show();
            return;
        }
        final Map<String, Uri> snapshot = selectedFiles;
        indexing = true;
        dataStatus = "Indexing selected plugin/BSA metadata (read-only, bounded)…";
        refreshStatus();
        io.execute(new Runnable() { @Override public void run() {
            final String result = indexFiles(tree, snapshot);
            runOnUiThread(new Runnable() { @Override public void run() {
                if (closing || !tree.equals(selectedTree) || snapshot != selectedFiles) return;
                indexing = false;
                dataStatus = dataInventory + "\n" + result;
                refreshStatus();
                Toast.makeText(SkyActivity.this, shortLine(result), Toast.LENGTH_LONG).show();
                if (reportDialog != null && reportDialog.isShowing()) reportDialog.setMessage(renderStatus + "\n" + surfaceStatus + "\n\n" + probeStatus + "\n\n" + dataStatus);
            } });
        } });
    }
    private String indexFiles(Uri tree, Map<String, Uri> files) {
        String master = null, archive = null;
        int masterMatches = 0;
        for (Map.Entry<String, Uri> entry : files.entrySet()) {
            String name = entry.getKey();
            String lower = name.toLowerCase(Locale.ROOT);
            if (lower.equals("skyrim.esm") || lower.equals("oblivion.esm")) {
                masterMatches++;
                if (entry.getValue() != null) master = name;
            }
            if (entry.getValue() != null && lower.endsWith(".bsa") &&
                    (archive == null || name.compareTo(archive) < 0)) archive = name;
        }
        if (masterMatches != 1) master = null;
        final String pluginResult = indexFile(tree, files, master, false);
        final String bsaResult = indexFile(tree, files, archive, true);
        return "Native read-only indexes: " + pluginResult + "; " + bsaResult + ". No world/load-order integration or game launch.";
    }
    private String indexFile(Uri tree, Map<String, Uri> files, String name, boolean archive) {
        if (name == null) return archive ? "No unambiguous BSA selected" : "No unambiguous Oblivion.esm or Skyrim.esm selected";
        if (closing || !tree.equals(selectedTree) || Thread.currentThread().isInterrupted()) return "FD index interrupted";
        try (ParcelFileDescriptor descriptor = ParcelFileDescriptor.adoptFd(openSelectedFile(files, name))) {
            // Borrow this descriptor in JNI; Java remains responsible for closing it.
            return nativeIndexDocument(descriptor.getFd(), archive);
        } catch (Exception unavailable) {
            return archive ? "BSA descriptor unavailable" : "Master descriptor unavailable";
        }
    }
    @Override protected void onDestroy() {
        closing = true;
        importCancelled = true;
        endGameProgress();
        safeDismiss(mainMenu);safeDismiss(resultDialog);deferredResult=null;
        dismissHeader();
        safeDismiss(reportDialog);
        selectedFiles = Collections.emptyMap();
        selectedTree = null;
        io.shutdownNow();
        gameIo.shutdownNow();
        super.onDestroy();
    }
    private static native void nativeSetUiViewport(int width,int height,int rotation);
    private static native void nativeResetCamera();
    private static native void nativeSelectMode(int mode);
    private native String[] nativeImportGameArchive(int fd, String privateImportRoot);
    private native String[] nativePrepareImportedData(String path);
    private static native void nativeDiscardPreparedData();
    private static native void nativeShowImportedData();
    private static native String nativeIndexDocument(int fd, boolean archive);
}
