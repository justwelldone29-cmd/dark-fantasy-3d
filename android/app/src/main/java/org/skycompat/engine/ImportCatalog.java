package org.skycompat.engine;

import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.nio.file.DirectoryStream;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;
import java.util.Locale;

/** A bounded metadata-only view of successfully committed app-private imports.
 * Nothing is recursively read, renamed, removed or reimported here. */
final class ImportCatalog {
    private static final int MAX_IMPORTS = 256;
    private static final int MAX_CHILDREN = 4096;
    private static final int MAX_DISPLAY_FILES = 80;
    private static final LinkOption NOFOLLOW = LinkOption.NOFOLLOW_LINKS;
    static final class Candidate {
        final File data;
        final String master;
        final long modified, bytes;
        final int files, directories, plugins, archives;
        final List<String> names;
        final boolean capped;
        Candidate(File data,String master,long modified,long bytes,int files,int directories,int plugins,int archives,List<String> names,boolean capped) {
            this.data=data;this.master=master;this.modified=modified;this.bytes=bytes;this.files=files;this.directories=directories;
            this.plugins=plugins;this.archives=archives;this.names=Collections.unmodifiableList(names);this.capped=capped;
        }
        String game() { return master.toLowerCase(Locale.ROOT).equals("oblivion.esm")?"Oblivion (TES IV)":"Skyrim (TES V)"; }
        String label() { return String.format(Locale.getDefault(), "%s — %d файлов, %.2f ГиБ",game(),files,bytes/1073741824.0); }
        String report() {
            StringBuilder s=new StringBuilder("Сохранённые данные: ").append(game()).append("\nMaster: ").append(master)
                .append("\nФайлов верхнего уровня: ").append(files).append(" (ESM/ESP/ESL: ").append(plugins).append(", BSA: ").append(archives)
                .append(")\nПодпапок: ").append(directories).append("\nРазмер файлов верхнего уровня: ").append(bytes).append(" байт\n\n");
            for(String name:names) s.append(name).append('\n');
            if(capped||files>names.size())s.append("… Список ограничен.\n");
            return s.append("\nЭто быстрый каталог, без индексации всего ESM/BSA. Данные не удаляются. Предпросмотр ячейки — отдельная экспериментальная операция.").toString();
        }
    }
    static List<Candidate> discover(List<File> roots) {
        List<Candidate> found=new ArrayList<>();
        for(File supplied:roots) {
            if(supplied==null||found.size()>=MAX_IMPORTS)continue;
            try {
                File root=supplied.getCanonicalFile();
                if(!Files.isDirectory(root.toPath(),NOFOLLOW))continue;
                int examined=0;
                try(DirectoryStream<Path> children=Files.newDirectoryStream(root.toPath())) {
                    for(Path directory:children) {
                        if(++examined>MAX_IMPORTS*2||found.size()>=MAX_IMPORTS)break;
                        if(!directory.getFileName().toString().matches("import-[A-Za-z0-9]{6}")||!Files.isDirectory(directory,NOFOLLOW))continue;
                        try { Candidate candidate=inspect(root,directory.resolve("Data").toFile()); if(candidate!=null)found.add(candidate); }
                        catch(IOException|RuntimeException unavailable) { /* Never modify a failed candidate. */ }
                    }
                }
            } catch(IOException|RuntimeException unavailable) { /* Other private root may still be accessible. */ }
        }
        Collections.sort(found,new Comparator<Candidate>() { @Override public int compare(Candidate a,Candidate b) { int byTime=Long.compare(b.modified,a.modified);return byTime!=0?byTime:a.data.getPath().compareTo(b.data.getPath()); } });
        return found;
    }
    static Candidate inspect(File suppliedRoot,File suppliedData)throws IOException {
        File root=suppliedRoot.getCanonicalFile(),data=suppliedData.getCanonicalFile();
        File parent=data.getParentFile();
        if(parent==null||parent.getParentFile()==null||!parent.getParentFile().equals(root)||!parent.getName().matches("import-[A-Za-z0-9]{6}")||!"Data".equals(data.getName()))return null;
        if(!Files.isDirectory(root.toPath(),NOFOLLOW)||!Files.isDirectory(suppliedData.toPath(),NOFOLLOW)||!Files.isDirectory(parent.toPath(),NOFOLLOW)||!data.equals(suppliedData.getAbsoluteFile()))return null;
        String master=null;int masterMatches=0,files=0,dirs=0,plugins=0,archives=0,seen=0;long bytes=0;
        boolean capped=false;List<String> names=new ArrayList<>();
        try(DirectoryStream<Path> children=Files.newDirectoryStream(data.toPath())) {
            for(Path child:children) {
                if(++seen>MAX_CHILDREN){capped=true;break;}
                if(Files.isDirectory(child,NOFOLLOW)){++dirs;continue;}
                if(!Files.isRegularFile(child,NOFOLLOW))continue;
                String name=child.getFileName().toString(),lower=name.toLowerCase(Locale.ROOT);long length=Files.size(child);
                ++files;bytes=length>Long.MAX_VALUE-bytes?Long.MAX_VALUE:bytes+length;
                if(lower.endsWith(".esm")||lower.endsWith(".esp")||lower.endsWith(".esl"))++plugins;
                if(lower.endsWith(".bsa"))++archives;
                if(lower.equals("oblivion.esm")||lower.equals("skyrim.esm")) {
                    ++masterMatches; // ZIP/RAR importer already validated framing before commit.
                    if(length>=(lower.equals("oblivion.esm")?20:24)) {
                        try(InputStream input=Files.newInputStream(child)) {
                            if(input.read()=='T'&&input.read()=='E'&&input.read()=='S'&&input.read()=='4')master=name;
                        }
                    }
                }
                if(names.size()<MAX_DISPLAY_FILES)names.add(clean(name)+"  ("+length+" B)");
            }
        }
        if(masterMatches!=1||master==null||capped)return null; // No ambiguous, incomplete or unverified candidate.
        Collections.sort(names,String.CASE_INSENSITIVE_ORDER);
        return new Candidate(data,master,Math.max(parent.lastModified(),data.lastModified()),bytes,files,dirs,plugins,archives,names,capped);
    }
    private static String clean(String name) {
        StringBuilder s=new StringBuilder();
        for(int i=0;i<Math.min(name.length(),180);i++){char c=name.charAt(i);s.append(Character.isISOControl(c)?'?':c);}
        return s.toString();
    }
}
