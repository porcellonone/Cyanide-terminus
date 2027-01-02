//
//  cylinder_build.h
//  Cyanide
//
//  How Cylinder (cylinder.m) reads the pages of a home screen and builds, in
//  SpringBoard, the lists of NSInvocations that move them. Shared with PlsDontCrack.
//

#ifndef cylinder_build_h
#define cylinder_build_h

#import <Foundation/Foundation.h>
#import "cylinder_home.h"
#import "cylinder_recorder.h"

// Installations a scroll view can have, one for each width.
#define CYL_SLOTS 2
// Added to the page number in the second one's keys.
#define CYL_SLOT_PAGES 4096

// Cell numbers.
enum { C_RUN, C_PAGES, C_X, C_ENUM, C_LAYER, C_KEY, C_ANIM, C_TODO, C_LEVEL, C_ROUGH, C_COUNT };

typedef struct {
    long firstPage, lastPage;
    CylGeometry geometry;
    double screenWidth;    // of the scroll view
    double step;           // how far one page turn scrolls
    int visible;           // pages next to each other on the screen
    double inset;          // from where a page's step begins to its own left edge
    int slot;              // which installation this is for
    double pageWidth;      // a page itself, without the space around it
    double middle[4];      // where the middle of a page is on the screen, in each place; 0: no page is there now
} CylLayout;

typedef struct {
    uint64_t keep;       // NSMutableArray that owns everything built
    uint64_t cells;      // C_COUNT cells of 8 bytes, then one for arguments
    uint64_t none;       // an empty array
    uint64_t invoke;     // @selector(invoke)
    int slot;            // which installation this is
    bool failed;
} CylBuild;

// A name on the scroll view's layer, as an installation has it.
NSString *cyl_in_slot(NSString *text, int slot);
bool cyl_set_in_slot(uint64_t layer, const char *key, int slot, uint64_t value);

double cyl_key(double x, double y, long page);
NSArray<NSValue *> *cyl_reading_order(NSArray<NSValue *> *icons);
double cyl_screen_width(const CylHome *home);
// `cells` gets the origins of all places of the grid; nil if they aren't needed.
bool cyl_read_layout(const CylHome *home, int slot, CylLayout *layout, NSMutableDictionary<NSNumber *, NSArray<NSValue *> *> *pages,
                     NSMutableArray<NSValue *> *cells);
// The same for the way the phone isn't held now, given how it is now; false if that
// makes no difference.
bool cyl_read_turned(const CylHome *home, const CylLayout *now, NSDictionary<NSNumber *, NSArray<NSValue *> *> *nowPages, int slot,
                     CylLayout *layout, NSMutableDictionary<NSNumber *, NSArray<NSValue *> *> *pages,
                     NSMutableArray<NSValue *> *cells);

uint64_t cyl_calloc(size_t size);
uint64_t cyl_keep(CylBuild *b, uint64_t obj);
uint64_t cyl_string(CylBuild *b, const char *text);
uint64_t cyl_cell(const CylBuild *b, int cell);
void cyl_argument(CylBuild *b, uint64_t inv, int index, uint64_t value);
uint64_t cyl_inv(CylBuild *b, uint64_t target, const char *sel, const char *types, uint64_t a0, uint64_t a1);
uint64_t cyl_list(CylBuild *b);
void cyl_add(CylBuild *b, uint64_t list, uint64_t inv);
void cyl_add_result(CylBuild *b, uint64_t list, uint64_t inv, int cell);
void cyl_add_load(CylBuild *b, uint64_t list, uint64_t inv, int index, int cell);
uint64_t cyl_run(CylBuild *b, uint64_t list);
uint64_t cyl_eval(CylBuild *b, NSString *format, uint64_t object);
// `key` begins with "cyl" or "fold"; that tweak's empty list runs otherwise.
void cyl_add_if(CylBuild *b, uint64_t list, uint64_t layer, NSString *condition, const char *key);
void cyl_add_smooth(CylBuild *b, uint64_t list, uint64_t layer, const char *pages, const char *mark);
void cyl_roughen(uint64_t icons, const char *mark);
uint64_t cyl_send_table(CylBuild *b, NSDictionary *table);
uint64_t cyl_later(CylBuild *b, uint64_t inv, double delay);
uint64_t cyl_not_yet(CylBuild *b, uint64_t inv);
bool cyl_invoke(uint64_t inv);

#endif /* cylinder_build_h */
