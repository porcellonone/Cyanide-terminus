//
//  clear_backgrounds.h
//  Cyanide
//
//  Folders without their Liquid Glass background. Applied once; nothing runs
//  afterwards.
//

#ifndef clear_backgrounds_h
#define clear_backgrounds_h

#include <stdbool.h>

// Need an open SpringBoard session. `folders`: folder icons on the home screen
// and in the Dock; `openFolders`: behind the apps of an open folder.
bool clearbg_apply_in_session(bool folders, bool openFolders);
bool clearbg_stop_in_session(void);

#endif /* clear_backgrounds_h */
