//
//  icon_layout_file.h
//  Cyanide
//
//  Icon Layout Backup: the saved layout as a file to keep or to move to another
//  device. Works on the files themselves, without SpringBoard.
//

#import <Foundation/Foundation.h>

// Whether SpringBoard's folder can be read and written. Blocking: off the main
// thread, as are the two below.
BOOL cy_icon_layout_file_ready(void);
// The saved layout, or nil with the reason.
NSData *cy_icon_layout_file_read(NSString **problem);
// Keeps an imported layout next to the saved one; the next run can restore it.
// It doesn't take the saved one's place, which SpringBoard writes again each time
// an app opens. NO with the reason.
BOOL cy_icon_layout_file_import(NSData *data, NSString **problem);
// Why this is not an icon layout, or nil if it is one.
NSString *cy_icon_layout_data_problem(NSData *data);
