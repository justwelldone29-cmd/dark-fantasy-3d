#include "sky/probe.hpp"
#include "sky/import.hpp"
#include "sky/library.hpp"
#include <charconv>
#include <iostream>
#include <string_view>
#include <fcntl.h>
#include <unistd.h>
#include "sky/zip_import.hpp"
#include "sky/archive_import.hpp"
int main(int argc,char** argv){
 try{
   if(argc>=2&&(std::string_view(argv[1])=="--zip-import"||std::string_view(argv[1])=="--archive-import")){
    if(argc!=4){std::cerr<<"Usage: skyprobe --archive-import GAME_ARCHIVE PRIVATE_IMPORT_ROOT\n";return 2;}
    struct Fd{int fd=-1;~Fd(){if(fd>=0)close(fd);}} file{open(argv[2],O_RDONLY|O_CLOEXEC)};
    if(file.fd<0)throw std::runtime_error("cannot open local game archive");
    const auto imported=std::string_view(argv[1])=="--zip-import"?sky::zipimport::import_fd(file.fd,argv[3]):sky::archiveimport::import_game_fd(file.fd,argv[3]);
    std::cout<<"Imported "<<imported.extracted_files<<" files / "<<imported.extracted_bytes<<" bytes, "<<imported.skipped_files<<" skipped.\nData: "<<imported.data_directory<<"\n";
    auto report=sky::probe::run_imported_cell_probe(imported.data_directory);
    std::cout<<report.summary()<<"\n";
    return report.frame.vertices.empty()?1:0;
   }
   if(argc>=2&&std::string_view(argv[1])=="--import-cell"){
    if(argc!=5){std::cerr<<"Usage: skyprobe --import-cell DATA_DIR ORDERED_PLUGINS_CSV CELL_FORMID_HEX\n";return 2;}
    sky::importer::Request req;
    std::string_view names=argv[3];while(!names.empty()){auto comma=names.find(',');auto name=names.substr(0,comma);if(name.empty())throw std::invalid_argument("empty plugin name");req.ordered_plugins.emplace_back(name);if(comma==std::string_view::npos)break;names.remove_prefix(comma+1);if(names.empty())throw std::invalid_argument("empty final plugin name");}
    std::string_view form=argv[4];if(form.starts_with("0x")||form.starts_with("0X"))form.remove_prefix(2);
    auto [end,ec]=std::from_chars(form.data(),form.data()+form.size(),req.normalized_cell,16);
    if(ec!=std::errc{}||end!=form.data()+form.size()||!req.normalized_cell)throw std::invalid_argument("invalid FormID");
    auto lib=sky::library::DataLibrary::open(argv[2]);auto imported=sky::importer::import_cell(lib,req);
    std::cout<<"Technical cell import only: "<<imported.frame.vertices.size()<<" vertices, "<<imported.frame.indices.size()<<" indices; LAND "<<imported.terrain_vertices<<", references "<<imported.refs_loaded<<"/"<<imported.refs_total<<", static NIF meshes "<<imported.static_meshes<<"\n";
    for(auto& d:imported.diagnostics)std::cerr<<"Unsupported: "<<d<<"\n";
    return imported.frame.vertices.empty()?1:0;
   }
   if(argc!=3){std::cerr<<"Usage: skyprobe --self-test WRITABLE_DIRECTORY\n       skyprobe --terrain-test WRITABLE_DIRECTORY\n       skyprobe --location-test WRITABLE_DIRECTORY\n       skyprobe --data LEGAL_SKYRIM_DATA_DIRECTORY\n       skyprobe --archive-import GAME_ARCHIVE PRIVATE_IMPORT_ROOT\n       skyprobe --import-cell DATA_DIR ORDERED_PLUGINS_CSV CELL_FORMID_HEX\n";return 2;}
   sky::probe::Report r;
   std::string_view mode=argv[1];
   if(mode=="--self-test")r=sky::probe::run_technical_probe(argv[2]);
   else if(mode=="--terrain-test")r=sky::probe::run_terrain_probe(argv[2]);
   else if(mode=="--oblivion-location-test")r=sky::probe::run_oblivion_location_probe(argv[2]);
   else if(mode=="--location-test")r=sky::probe::run_location_probe(argv[2]);
   else if(mode=="--preview-data")r=sky::probe::run_imported_cell_probe(argv[2]);
   else if(mode=="--data")r=sky::probe::probe_directory(argv[2]);
   else {std::cerr<<"Unknown option\n";return 2;}
   std::cout<<r.summary()<<"\n";
   return r.ok()?0:1;
 }catch(const std::exception& e){std::cerr<<"Probe: "<<e.what()<<"\n";return 1;}
}
