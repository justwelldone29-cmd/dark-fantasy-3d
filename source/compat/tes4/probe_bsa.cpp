#include <components/bsa/compressedbsafile.hpp>
#include <fstream>
#include <iostream>
#include <iterator>
#include <stdexcept>

int main(int argc, char** argv) try {
    if (argc != 3) throw std::runtime_error("usage: tes4-bsa-probe BSA REFERENCE_DDS");
    std::ifstream ref(argv[2], std::ios::binary);
    if (!ref) throw std::runtime_error("missing comparison DDS");
    std::string expected{std::istreambuf_iterator<char>(ref), {}};
    if (expected.size() != 144 || !expected.starts_with("DDS ")) throw std::runtime_error("wrong comparison DDS");
    if (Bsa::BSAFile::detectVersion(argv[1]) != Bsa::BsaVersion::Compressed) throw std::runtime_error("wrong container");
    Bsa::CompressedBSAFile archive;
    archive.open(argv[1]);
    const auto& files = archive.getList();
    if (files.size() != 1 || files.at(0).name() != "textures\\probe.dds") throw std::runtime_error("wrong member list");
    auto in = archive.getFile(&files.at(0));
    std::string actual{std::istreambuf_iterator<char>(*in), {}};
    if (actual != expected) throw std::runtime_error("extracted DDS bytes differ");
    std::cout << "PASS BSA v103 (" << std::filesystem::path(argv[1]).filename().string() << "): found textures/probe.dds, extracted all 144 bytes identical to generated DDS\n";
} catch(const std::exception& e) { std::cerr << "FAIL: " << e.what() << '\n'; return 1; }
