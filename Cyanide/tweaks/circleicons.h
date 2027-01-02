//
//  circleicons.h
//  Cyanide
//
//  Circle Icons: round, or rounder, app and folder icons: on the home screen, in
//  the Dock, in open folders and in the App Library, each on its own.
//  Applied once; nothing runs afterwards.
//

#ifndef circleicons_h
#define circleicons_h

#import <stdbool.h>

// How round, in percent: 100 is a circle, an icon's usual shape is about 52.
// Icons are drawn with their corners cut, so they can't have less than usual.
enum { CIRCLE_ICONS_ROUNDNESS_MIN = 60, CIRCLE_ICONS_ROUNDNESS_MAX = 100 };

// Where icons are round. Everywhere else they have their usual shape.
enum {
    CIRCLE_ICONS_HOME = 1 << 0,
    CIRCLE_ICONS_DOCK = 1 << 1,         // the iPad Dock with its recent apps too
    CIRCLE_ICONS_FOLDERS = 1 << 2,      // open ones; closed ones are icons of their place
    CIRCLE_ICONS_LIBRARY = 1 << 3,
    CIRCLE_ICONS_EVERYWHERE = CIRCLE_ICONS_HOME | CIRCLE_ICONS_DOCK | CIRCLE_ICONS_FOLDERS | CIRCLE_ICONS_LIBRARY,
};

// Both need an open SpringBoard session.
bool circleicons_apply_in_session(long roundness, unsigned places);
bool circleicons_stop_in_session(void);

#endif /* circleicons_h */
