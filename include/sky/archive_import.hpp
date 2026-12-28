#pragma once
#include "sky/zip_import.hpp"

namespace sky::archiveimport {
// Explicitly selected, seekable local file descriptor only. Dispatch by
// signature to existing bounded ZIP reader or RAR/RAR5 libarchive reader.
// Result and limits are the same as ZIP. Only allowed game Data resources
// are written into a new private committed import. No executable files,
// self-extracting archives, encrypted files, or multivolume archives.
zipimport::Result import_game_fd(int borrowed_fd,const std::filesystem::path& private_imports_root,
                                const zipimport::Limits& limits={},
                                zipimport::ProgressCallback progress={},
                                zipimport::CancelCallback cancelled={});
} // namespace sky::archiveimport
