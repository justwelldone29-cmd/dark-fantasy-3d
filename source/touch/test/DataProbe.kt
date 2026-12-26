import file.FileAccessException
import file.FileAccessFailure
import file.GameDataCheck
import file.GameDataValidator
import file.GameFileAccess
import java.io.File

private object LocalAccess : GameFileAccess {
    override fun list(dir: File): List<String> = dir.list()?.toList()
        ?: throw FileAccessException(FileAccessFailure.NOT_FOUND, dir, "unreadable test path")
    override fun isDirectory(file: File): Boolean = file.isDirectory
    override fun readHead(file: File, count: Int): ByteArray =
        file.inputStream().use { it.readNBytes(count) }
}
fun main(args: Array<String>) {
    val root = File(args.single()).apply { mkdirs() }
    // Newly written ASCII markers only. Not a real .esm/.bsa or an engine-load test.
    val validator = GameDataValidator(LocalAccess) { true }
    val ordinaryTES4 = File(root, "Oblivion").apply { mkdir() }
    File(ordinaryTES4, "Data").apply { mkdir(); File(this, "Oblivion.esm").writeText("TES4") }
    val result = validator.validate(ordinaryTES4)
    check(result is GameDataCheck.MissingGameFiles && result.missing.toSet() == setOf("Morrowind.ini", "Data Files")) { "$result" }
    val ordinaryTES3 = File(root, "Morrowind").apply { mkdir() }
    File(ordinaryTES3, "Morrowind.ini").writeText("[General]\n")
    val data = File(ordinaryTES3, "Data Files").apply { mkdir() }
    val master = File(data, "Morrowind.esm")
    master.writeText("TES")
    check(validator.validate(ordinaryTES3) is GameDataCheck.ReadFailed)
    master.writeText("TES3")
    check(validator.validate(ordinaryTES3) is GameDataCheck.Valid)
    check(master.delete())
    File(data, "Example.esm").writeText("TEST")
    check(validator.validate(ordinaryTES3) is GameDataCheck.Valid)
    println("PASS: 4 synthetic directory probes; stock TES4-shaped layout rejected, truncated header rejected; alternate four-byte marker accepted. Selection is not engine compatibility.")
}
