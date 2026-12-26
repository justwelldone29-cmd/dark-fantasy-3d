// Native host test of the actual OpenMW TES3 readers, without substitutes.
#include <components/esm3/esmreader.hpp>
#include <components/esm3/loadcell.hpp>
#include <components/esm3/loadland.hpp>
#include <components/esm3/loadltex.hpp>
#include <components/esm3/loadregn.hpp>
#include <components/esm3/loadstat.hpp>
#include <algorithm>
#include <cmath>
#include <iostream>
#include <map>
#include <set>
#include <stdexcept>

using Grid = std::pair<int,int>;
static void check(bool ok, const char* message) { if (!ok) throw std::runtime_error(message); }
int main(int argc, char** argv) try {
    check(argc==2 || argc==3, "usage: world-probe WORLD [MASTER]");
    ESM::ESMReader reader; reader.open(argv[1]); reader.setIndex(1);
    check(std::abs(reader.esmVersionF()-1.3f)<1e-6f && reader.getRecordCount()==26, "TES3 header");
    const auto& masters=reader.getGameFiles();
    check(masters.size()==1 && masters.front().name=="template.omwgame" && masters.front().size==150647, "master dependency");
    if (argc==3) {
        ESM::ESMReader master; master.open(argv[2]);
        check(std::filesystem::file_size(argv[2])==masters.front().size, "master file size");
        unsigned players=0, templateCells=0; bool hasStart=false;
        while(master.hasMoreRecs()) {
            auto name=master.getRecName(); master.getRecHeader();
            if(name=="CELL") { ESM::Cell c{}; bool deleted; c.load(master,deleted); ++templateCells;
                 if(!deleted && c.isExterior() && c.getGridX()==0 && c.getGridY()==0) hasStart=true; }
            else if(name=="NPC_") { if(master.isNextSub("NAME")) { auto id=master.getRefId(); if(id==ESM::RefId::stringRefId("Player")) ++players; } master.skipRecord(); }
            else master.skipRecord();
        }
        check(players==1 && hasStart && templateCells==1, "master player/expected blank map");
    }
    std::map<Grid,ESM::LandRecordData> terrain; std::set<Grid> cells; std::set<ESM::RefId> stats;
    std::set<std::uint32_t> refNumbers; std::set<unsigned> texIndices; unsigned recordCount=0, refs=0, regn=0;
    bool spawn=false;
    while(reader.hasMoreRecs()) {
        auto tag=reader.getRecName(); reader.getRecHeader(); ++recordCount; bool deleted=false;
        if(tag=="STAT") {
            ESM::Static x{}; x.load(reader,deleted); check(!deleted && !x.mModel.empty() && x.mId.toString().starts_with("fp_"),"STAT path/id");
            check(stats.insert(x.mId).second,"static duplicate");
        } else if(tag=="LTEX") {
            ESM::LandTexture x{}; x.load(reader,deleted); check(!deleted && !x.mTexture.empty(),"LTEX path");
            check(texIndices.insert(x.mIndex).second,"texture duplicate");
        } else if(tag=="REGN") {
            ESM::Region x{}; x.load(reader,deleted); check(!deleted && x.mId==ESM::RefId::stringRefId("frostpine_region"),"REGN id");
            unsigned sum=0; for(auto [k,v]:x.mData.mProbabilities) sum+=v; check(sum==100,"weather sum"); ++regn;
        } else if(tag=="CELL") {
            ESM::Cell x{}; x.load(reader,deleted,false); check(!deleted && x.isExterior(),"exterior cell");
            const Grid grid={x.getGridX(),x.getGridY()}; check(cells.insert(grid).second,"duplicate cell");
            check(x.mRegion==ESM::RefId::stringRefId("frostpine_region"),"world region");
            if(grid==Grid(0,0)) spawn=x.mName=="Frostpine Village";
            ESM::CellRef ref;
            while (ESM::Cell::getNextRef(reader,ref,deleted)) {
                check(!deleted && stats.contains(ref.mRefID), "missing referenced static");
                check(ref.mRefNum.mContentFile==1 && refNumbers.insert(ref.mRefNum.mIndex).second,"new ref identity");
                check(std::isfinite(ref.mPos.pos[2]) && ref.mScale>=0.5f && ref.mScale<=2.f,"invalid placement");
                check(static_cast<int>(std::floor(ref.mPos.pos[0]/8192))==grid.first
                   && static_cast<int>(std::floor(ref.mPos.pos[1]/8192))==grid.second,"placement in wrong cell");
                ++refs;
            }
        } else if(tag=="LAND") {
            ESM::Land x; x.load(reader,deleted); check(!deleted && x.mFlags==7,"LAND flags");
            auto [it,ok]=terrain.emplace(Grid{x.mX,x.mY},ESM::LandRecordData{}); check(ok,"duplicate LAND");
            reader.restoreContext(x.mContext); ESM::loadLandRecordData(x.mDataTypes,reader,it->second);
            auto& data=it->second;
            check((data.mDataLoaded&(ESM::Land::DATA_VHGT|ESM::Land::DATA_VTEX|ESM::Land::DATA_VNML|ESM::Land::DATA_VCLR))
                  ==(ESM::Land::DATA_VHGT|ESM::Land::DATA_VTEX|ESM::Land::DATA_VNML|ESM::Land::DATA_VCLR),"LAND data loaded");
            check(std::all_of(data.mTextures.begin(),data.mTextures.end(),[&](unsigned i){return i>0 && texIndices.contains(i-1);}),"LAND palette");
        } else throw std::runtime_error("unexpected record");
        check(!reader.hasMoreSubs(),"record has unread bytes");
    }
    check(recordCount==26 && refs==257 && spawn && terrain.size()==9 && cells.size()==9 && stats.size()==5 && regn==1 && texIndices.size()==2,"world record counts");
    check(terrain.at({0,0}).mHeights[32*65+32]==256.f,"spawn terrain level");
    unsigned seamTests=0;
    for (const auto& [g,d]:terrain) if(cells.contains(g)) {
        auto x=terrain.find({g.first+1,g.second}); auto y=terrain.find({g.first,g.second+1});
        for (int j=0;j<65;++j) {
            if(x!=terrain.end()) { check(d.mHeights[j*65+64]==x->second.mHeights[j*65],"terrain x seam"); ++seamTests; }
            if(y!=terrain.end()) { check(d.mHeights[64*65+j]==y->second.mHeights[j],"terrain y seam"); ++seamTests; }
        }
    } else throw std::runtime_error("LAND without CELL");
    std::cout << "PASS OpenMW ESMReader: 26 records, 5 STAT, 2 LTEX, REGN, 9 CELL and fully decoded LAND, 257 unique refs, " << seamTests << " matching terrain seam vertices, named spawn at z=256";
    if(argc==3) std::cout << "; master player/cell parsed";
    std::cout << '\n';
} catch(const std::exception& e){ std::cerr << "FAIL: " << e.what() << '\n'; return 1; }
