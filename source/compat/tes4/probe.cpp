// Exercises UNMODIFIED OpenMW reader + record loaders. No renderer, game or simulated APIs.
#include <components/esm4/readerutils.hpp>
#include <components/esm4/loadglob.hpp>
#include <components/esm4/loadstat.hpp>
#include <fstream>
#include <iostream>
#include <stdexcept>

static void check(bool ok, const char* message) { if (!ok) throw std::runtime_error(message); }

int main(int argc, char** argv) try {
    check(argc == 3, "usage: tes4-probe FILE VERSION");
    auto f = std::make_unique<std::ifstream>(argv[1], std::ios::binary);
    check(f->is_open(), "open fixture");
    ESM4::Reader r(std::move(f), argv[1], nullptr, nullptr);
    check(!r.hasFormVersion() && r.esmVersionF() == std::stof(argv[2]), "20-byte header/version");
    check(r.numRecords() == 4 && r.getAuthor() == "Synthetic fixture" && r.getGameFiles().empty(), "TES4 metadata");
    unsigned groups = 0, globals = 0, statics = 0;
    ESM4::ReaderUtils::readAll(r, [&](ESM4::Reader& in) {
        switch (in.hdr().record.typeId) {
        case ESM4::REC_GLOB: {
            in.getRecordData(); ESM4::GlobalVariable v{}; v.load(in);
            check(v.mEditorId == "ProbeValue" && v.mId.mIndex == 0x800 && v.mType == 'f' && v.mValue == 12.5f,
                  "GLOB fields"); ++globals; return true;
        }
        case ESM4::REC_STAT: {
            check((in.hdr().record.flags & 0x40000u) != 0, "compressed STAT expected");
            in.getRecordData(); ESM4::Static v{}; v.load(in);
            check(v.mEditorId == "ProbeMarker" && v.mId.mIndex == 0x801 && v.mBoundRadius == 9.5f,
                  "STAT fields");
            check(v.mModel.getOriginal() == "Synthetic\\Marker.nif" && v.mModel.getNormalized().value() == "synthetic/marker.nif", "STAT model path");
            ++statics; return true;
        }
        default: throw std::runtime_error("unexpected record");
        }
    }, [&](ESM4::Reader&) { ++groups; });
    check(groups == 2 && globals == 1 && statics == 1, "missing groups/records");
    std::cout << "PASS classic TES4 v" << r.esmVersionF() << ": 20-byte header, 2 GRUPs, GLOB=12.5, compressed STAT/EDID/MODL/MODB, normalized model path\n";
} catch(const std::exception& e) { std::cerr << "FAIL: " << e.what() << '\n'; return 1; }
