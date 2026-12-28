#include "sky/library.hpp"
#include "sky/data_fixture.hpp"
#include <cassert>
#include <chrono>
#include <filesystem>
#include <iostream>
namespace fs=std::filesystem;
using namespace sky;
int main(){
 const auto dir=fs::temp_directory_path()/("sky-library-test-"+std::to_string(std::chrono::steady_clock::now().time_since_epoch().count()));
 fs::create_directory(dir);
 try{
  data::fixtures::write_test_file(dir/"One.esm",data::fixtures::make_test_plugin());
  data::fixtures::write_test_file(dir/"A.bsa",data::fixtures::make_test_bsa(104));
  data::fixtures::write_test_file(dir/"B.bsa",data::fixtures::make_test_bsa(105));
  auto lib=library::DataLibrary::open(dir);
  assert(lib.plugins().size()==1&&lib.archives().size()==2&&lib.issues().empty());
  auto a=lib.read("TEST\\PROBE.TXT",0);
  assert(std::string(a.begin(),a.end())=="Native archive probe\n");
  bool refused=false;
  try{(void)lib.read("test/probe.txt");}catch(const std::exception&){refused=true;}
  assert(refused);
  refused=false;try{(void)lib.read("../outside.file");}catch(const std::exception&){refused=true;}assert(refused);
  fs::create_directory(dir/"TEST");data::Bytes loose={'L','O','O','S','E'};
  data::fixtures::write_test_file(dir/"TEST"/"Probe.Txt",loose);
  assert(lib.read("test/probe.txt")==loose);
  fs::remove(dir/"TEST"/"Probe.Txt");
  fs::create_symlink(dir/"One.esm",dir/"TEST"/"Probe.Txt");
  refused=false;try{(void)lib.read("test/probe.txt",0);}catch(const std::exception&){refused=true;}assert(refused);
  fs::remove_all(dir);
  std::cout<<"PASS DataLibrary: catalog, BSA, collision rejection, loose override, traversal and symlink rejection\n";
 }catch(...){fs::remove_all(dir);throw;}
}
