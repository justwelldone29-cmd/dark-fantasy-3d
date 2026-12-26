// SPDX-License-Identifier: GPL-3.0-or-later
package file

import android.content.Context
import constants.Constants
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.security.MessageDigest

/** Only installs this APK's public-domain/original test world into its private app directory. */
object BundledDemo {
    private const val ROOT = "demo_world"
    private const val SCHEMA = 1
    private val CONTENT = listOf("template.omwgame", "Frostpine.omwaddon")
    private const val START = "Frostpine Village"
    const val PROVENANCE = "FROSTPINE_BUNDLED_DEMO_V1"

    data class Member(val path: String, val size: Long, val sha: String)

    private fun hex(bytes: ByteArray) = bytes.joinToString("") { "%02x".format(it.toInt() and 255) }
    private fun hash(file: File): String {
        val md = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buf = ByteArray(65536)
            while (true) {
                val n = input.read(buf)
                if (n < 0) break
                md.update(buf, 0, n)
            }
        }
        return hex(md.digest())
    }
    private fun requireValid(value: Boolean, message: String) {
        if (!value) throw IOException(message)
    }
    private fun safePath(path: String) = path.isNotEmpty() &&
        !path.startsWith('/') && !path.contains('\\') && !path.contains(':') &&
        path.split('/').all { it.isNotEmpty() && it != "." && it != ".." } &&
        !path.any { it.code < 32 }

    /** Manifest binds the exact asset set. Uses a new directory per content hash. */
    fun install(context: Context): File {
        val raw = context.assets.open("$ROOT/manifest.json").use { it.readBytes() }
        val manifest = JSONObject(raw.toString(Charsets.UTF_8))
        requireValid(manifest.getInt("schema") == SCHEMA, "Bad demo manifest schema")
        val content = manifest.getJSONArray("content")
        requireValid((0 until content.length()).map { content.getString(it) } == CONTENT, "Unexpected demo content order")
        requireValid(manifest.getString("start") == START, "Unexpected demo start")
        val arr = manifest.getJSONArray("files")
        val members = (0 until arr.length()).map {
            val m = arr.getJSONObject(it)
            Member(m.getString("path"), m.getLong("size"), m.getString("sha256"))
        }
        val paths = members.map { it.path }
        requireValid(paths.distinct().size == paths.size && paths.all(::safePath), "Duplicate or unsafe demo asset")
        requireValid(CONTENT.all { "data/$it" in paths } && "settings.cfg" in paths && "licenses.json" in paths, "Missing demo payload")
        val id = hex(MessageDigest.getInstance("SHA-256").digest(raw))
        val root = File(context.filesDir, "bundle/$ROOT/$id")
        requireValid(root.isDirectory || root.mkdirs(), "Could not create private demo storage")
        for (m in members) {
            requireValid(m.size >= 0L && m.sha.matches(Regex("[0-9a-f]{64}")), "Invalid asset receipt: ${m.path}")
            val target = File(root, m.path)
            requireValid(target.canonicalPath.startsWith(root.canonicalPath + File.separator), "Demo member outside private storage")
            if (target.isFile && target.length() == m.size && hash(target) == m.sha) continue
            requireValid(target.parentFile?.let { it.isDirectory || it.mkdirs() } == true, "Demo folder unavailable")
            val temp = File(target.parentFile, "." + target.name + ".install")
            try {
                context.assets.open("$ROOT/${m.path}").use { input ->
                    temp.outputStream().use { output -> input.copyTo(output) }
                }
                requireValid(temp.length() == m.size && hash(temp) == m.sha, "Demo asset hash mismatch: ${m.path}")
                requireValid(temp.renameTo(target), "Demo asset installation failed: ${m.path}")
            } finally { if (temp.isFile) temp.delete() }
        }
        return root
    }

    /** No game folder chooser, Bethesda archive, INI converter, or user plugin discovery. */
    fun configure(context: Context) {
        val root = install(context)
        val data = File(root, "data")
        val settings = File(Constants.USER_CONFIG, "settings.cfg")
        if (!settings.exists()) {
            requireValid(GameInstaller.writeAtomically(settings, File(root, "settings.cfg").readText()), "Could not initialise demo settings")
        } else {
            // The Controls page can create settings.cfg before the first Play.
            // Retain user UI/graphics values, but always guarantee the template model paths
            // and actor navmesh settings needed by this standalone game's records.
            fun values(lines: List<String>): Map<String, LinkedHashMap<String,String>> {
                val result = linkedMapOf<String, LinkedHashMap<String,String>>()
                var section = ""
                for (line in lines) {
                    val t = line.trim()
                    if (t.startsWith("[") && t.endsWith("]")) section = t.substring(1,t.length-1)
                    else if (section.isNotEmpty() && !t.startsWith("#") && "=" in t) {
                        val key = t.substringBefore("=").trim()
                        result.getOrPut(section) { linkedMapOf() }[key] = t.substringAfter("=").trim()
                    }
                }
                return result
            }
            val required = values(File(root, "settings.cfg").readLines())
            val current = settings.readLines()
            val out = mutableListOf<String>()
            val remaining = required.mapValues { LinkedHashMap(it.value) }.toMutableMap()
            var section = ""
            fun flush() {
                remaining.remove(section)?.forEach { (k,v) -> out.add("$k = $v") }
            }
            for (line in current) {
                val t = line.trim()
                if (t.startsWith("[") && t.endsWith("]")) {
                    flush()
                    section = t.substring(1,t.length-1)
                    out.add(line)
                } else {
                    val k = if (!t.startsWith("#") && "=" in t) t.substringBefore("=").trim() else ""
                    val v = required[section]?.get(k)
                    if (v == null) out.add(line)
                    else {
                        out.add("$k = $v")
                        remaining[section]?.remove(k)
                    }
                }
            }
            flush()
            remaining.forEach { (s,vs) ->
                out.add("[$s]")
                vs.forEach { (k,v) -> out.add("$k = $v") }
            }
            requireValid(GameInstaller.writeAtomically(settings, out.joinToString("\n", postfix = "\n")), "Could not merge required demo settings")
        }
        val base = File(Constants.OPENMW_BASE_CFG).readLines().filterNot {
            val line = it.trim()
            listOf("config=", "resources=", "data=", "data-local=", "user-data=", "content=", "fallback-archive=", "groundcover=", "start=", "skip-menu=", "new-game=").any(line::startsWith)
        }
        fun path(file: File) = "\""+file.absolutePath+"\""
        val cfg = buildString {
            append("# ").append(PROVENANCE).append('\n')
            base.forEach { append(it).append('\n') }
            append("config=").append(path(File(Constants.USER_CONFIG))).append('\n')
            append("resources=").append(path(File(Constants.RESOURCES))).append('\n')
            append("user-data=").append(path(File(Constants.USER_FILE_STORAGE))).append('\n')
            append("data=").append(path(data)).append('\n')
            CONTENT.forEach { append("content=").append(it).append('\n') }
            append("start=").append(START).append('\n')
            append("skip-menu=1\nnew-game=0\n")
        }
        requireValid(GameInstaller.writeAtomically(File(Constants.OPENMW_CFG), cfg), "Could not write bundled demo config")
    }
}
