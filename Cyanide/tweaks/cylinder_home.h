//
//  cylinder_home.h
//  Cyanide
//
//  Finding the home screens, written for Cylinder (cylinder.m) and shared with
//  Circle Icons.
//

#ifndef cylinder_home_h
#define cylinder_home_h

#import <stdbool.h>
#import <stdint.h>

typedef struct {
    uint64_t folderView, scrollView, layer;
    double screenHeight;
    // Set by cylinder.m: the window scene if this is one of two home screens, and
    // whether its screen is off.
    uint64_t scene;
    bool dark;
} CylHome;

int cyl_find_homes(CylHome *homes, int cap);

// [obj sel:a0 :a1], and the same on the main thread. 0 for a nil object.
uint64_t cyl_send(uint64_t obj, const char *sel, uint64_t a0, uint64_t a1);
uint64_t cyl_main(uint64_t obj, const char *sel, uint64_t a0, uint64_t a1);
// [obj valueForKey:key] and [obj setValue:value forKey:key] on the main thread.
uint64_t cyl_get(uint64_t obj, const char *key);
bool cyl_set(uint64_t obj, const char *key, uint64_t value);
uint64_t cyl_number(double value);
// [array filteredArrayUsingPredicate:condition] on the main thread.
uint64_t cyl_filtered(uint64_t array, const char *condition);

#endif /* cylinder_home_h */
