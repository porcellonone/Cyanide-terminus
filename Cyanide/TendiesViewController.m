//
//  TendiesViewController.m
//  Cyanide
//
//  Settings → Lara → Tendies Wallpapers. Pick .tendies files and they are
//  installed right away (tweaks/tendies.m); the wallpapers Cyanide added are
//  listed and can be removed one by one (swipe) or all at once.
//

#import "TendiesViewController.h"
#import "SettingsViewController.h"
#import "tweaks/tendies.h"
#import "utils/file_access.h"
#import "Localization/CyanideLanguage.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static NSString * const kTDCredit =
    @"The .tendies format is Nugget's, by leminlimez. Installing follows Nugget and mond by rooootdev.";

typedef NS_ENUM(NSInteger, TDSection) {
    TDSectionActions,
    TDSectionAdded,
    TDSectionCount,
};

@interface TendiesViewController () <UIDocumentPickerDelegate>
@property (nonatomic, copy) NSArray<NSDictionary *> *added;
@property (nonatomic) BOOL busy;
@end

@implementation TendiesViewController

- (instancetype)init
{
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) self.title = @"Tendies Wallpapers";
    return self;
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.added = tendies_added();
}

#pragma mark Running

- (void)run:(NSString *)name work:(BOOL (^)(NSString **message))work done:(void (^)(BOOL ok, NSString *message))done
{
    if (self.busy) return;
    self.busy = YES;
    self.status = [name stringByAppendingString:@"…"];
    [self.tableView reloadData];
    __weak typeof(self) weakSelf = self;
    settings_mobile_file_tool_async("Tendies", work, ^(BOOL ok, NSString *message) {
        typeof(self) me = weakSelf;
        if (!me) return;
        me.busy = NO;
        me.added = tendies_added();
        if ([message isEqualToString:kSettingsFullExploitRequiredMessage]) {
            me.problem = kSettingsNoKernelAccessHint;
            [me.tableView reloadData];
            settings_tool_needs_exploit(me, me.tableView, @"Tendies Wallpapers", ^{
                [weakSelf run:name work:work done:done];
            });
            return;
        }
        if (ok) me.status = message;
        else me.problem = message ?: @"It didn't work. Check the log.";
        if (done) done(ok, message);
        [me.tableView reloadData];
    });
}

// iOS 27. A step of its own: it needs a SpringBoard session, which the files
// don't, and on some devices there is only one per launch.
- (void)restartPosterBoard
{
    if (self.busy) return;
    __weak typeof(self) weakSelf = self;
    void (^askForAccess)(void) = ^{
        typeof(self) me = weakSelf;
        if (!me) return;
        me.problem = kSettingsNoKernelAccessHint;
        [me.tableView reloadData];
        settings_tool_needs_exploit(me, me.tableView, @"Tendies Wallpapers", ^{ [weakSelf restartPosterBoard]; });
    };
    if (!settings_kernel_access_available()) { askForAccess(); return; }
    self.busy = YES;
    self.status = @"Restarting PosterBoard…";
    [self.tableView reloadData];
    settings_springboard_tool_async("Tendies", ^BOOL{ return tendies_restart_posterboard_in_session(); },
                                    ^(BOOL ok, NSString *message) {
        typeof(self) me = weakSelf;
        if (!me) return;
        me.busy = NO;
        if ([message isEqualToString:kSettingsFullExploitRequiredMessage]) { askForAccess(); return; }
        if (ok) me.status = @"PosterBoard restarted. The wallpapers are in the gallery now.";
        else me.problem = message ?: @"It didn't work. Check the log.";
        [me.tableView reloadData];
    });
}

- (void)pickFiles
{
    if (self.busy) return;
    // .tendies has no registered type; it is a zip, so any data file is offered.
    UIDocumentPickerViewController *picker =
        [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[ UTTypeZIP, UTTypeData ] asCopy:YES];
    picker.allowsMultipleSelection = YES;
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls
{
    if (urls.count == 0) return;
    NSArray<NSURL *> *files = [urls copy];
    __block NSUInteger count = 0;
    __weak typeof(self) weakSelf = self;
    [self run:@"Installing" work:^BOOL(NSString **message) {
        BOOL ok = tendies_install(files, &count, message);
        for (NSURL *url in files) [NSFileManager.defaultManager removeItemAtURL:url error:nil];  // our picked copies
        return ok;
    } done:^(BOOL ok, NSString *message) {
        typeof(self) me = weakSelf;
        if (!ok || !me) return;
        NSString *body = [NSString stringWithFormat:
            @"%lu wallpaper%@ added. Long-press the Lock Screen, tap +, and pick it from the gallery (Collections, or Photos for video wallpapers).%@",
            (unsigned long)count, count == 1 ? @"" : @"s",
            message.length ? [@"\n\n" stringByAppendingString:CyanideLocalized(message)] : @""];
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Wallpapers Installed" message:body
                                                             preferredStyle:UIAlertControllerStyleAlert];
        BOOL restart = file_access_applies();
        if (restart) [ac addAction:[UIAlertAction actionWithTitle:@"Restart PosterBoard" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [weakSelf restartPosterBoard];
        }]];
        [ac addAction:[UIAlertAction actionWithTitle:restart ? @"Later" : @"OK"
                                               style:restart ? UIAlertActionStyleCancel : UIAlertActionStyleDefault handler:nil]];
        [me presentViewController:ac animated:YES completion:nil];
    }];
}

- (void)removePaths:(NSArray<NSString *> *)paths title:(NSString *)title
{
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title
        message:file_access_applies()
            ? @"Removes the wallpaper. The gallery changes after PosterBoard restarts. If it is your current Lock Screen, choose another one first. Apple's wallpapers aren't touched."
            : @"Removes the wallpaper from the gallery and restarts PosterBoard. If it is your current Lock Screen, choose another one first. Apple's wallpapers aren't touched."
        preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"Remove" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [weakSelf run:@"Removing" work:^BOOL(NSString **message) {
            return tendies_remove(paths, message);
        } done:nil];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

#pragma mark Table

- (NSArray<NSString *> *)actions
{
    NSMutableArray *actions = [NSMutableArray arrayWithObject:@"Install .tendies Files…"];
    // Also with nothing added: the last one may just have been removed.
    if (file_access_applies()) [actions addObject:@"Restart PosterBoard"];
    if (self.added.count) [actions addObject:@"Remove All Added"];
    return actions;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView
{
    return TDSectionCount;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    if (section == TDSectionActions) return [self actions].count;
    return self.added.count ? (NSInteger)self.added.count : 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section
{
    return section == TDSectionAdded ? CyanideLocalized(@"Added by Cyanide") : nil;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section
{
    if (section == TDSectionActions) {
        NSString *help = CyanideLocalized(file_access_applies()
            ? @"Adds .tendies wallpapers to the Lock Screen wallpaper gallery. They show up after PosterBoard restarts: use Restart PosterBoard, or restart your device. A respring isn't enough. Install a few at a time: PosterBoard gets slow with many custom wallpapers."
            : @"Adds .tendies wallpapers to the Lock Screen wallpaper gallery. PosterBoard restarts afterwards, so the Lock Screen may flash. Install a few at a time: PosterBoard gets slow with many custom wallpapers.");
        return self.status.length ? [NSString stringWithFormat:@"%@\n\n%@", CyanideLocalized(self.status), help] : help;
    }
    return self.added.count ? [CyanideLocalized(@"Swipe a wallpaper to remove it.\n\n") stringByAppendingString:CyanideLocalized(kTDCredit)] : CyanideLocalized(kTDCredit);
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    UIListContentConfiguration *c = cell.defaultContentConfiguration;
    if (indexPath.section == TDSectionActions) {
        NSString *action = [self actions][indexPath.row];
        BOOL remove = [action isEqualToString:@"Remove All Added"];
        c.text = CyanideLocalized(action);
        c.image = [UIImage systemImageNamed:remove ? @"trash" : indexPath.row == 0 ? @"square.and.arrow.down" : @"arrow.clockwise"];
        c.textProperties.color = self.busy ? UIColor.secondaryLabelColor
                                           : (remove ? UIColor.systemRedColor : self.view.tintColor);
        c.imageProperties.tintColor = c.textProperties.color;
    } else if (self.added.count == 0) {
        c.text = CyanideLocalized(@"None yet");
        c.textProperties.color = UIColor.secondaryLabelColor;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        NSDictionary *item = self.added[indexPath.row];
        c.text = item[@"name"];
        NSDate *date = item[@"date"];
        if ([date isKindOfClass:NSDate.class])
            c.secondaryText = [NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterMediumStyle
                                                             timeStyle:NSDateFormatterShortStyle];
        c.image = [UIImage systemImageNamed:@"photo.on.rectangle"];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    cell.contentConfiguration = c;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section != TDSectionActions || self.busy) return;
    NSString *action = [self actions][indexPath.row];
    if (indexPath.row == 0) {
        [self pickFiles];
    } else if ([action isEqualToString:@"Restart PosterBoard"]) {
        [self restartPosterBoard];
    } else {
        [self removePaths:nil title:[NSString stringWithFormat:@"Remove %lu Wallpaper%@?",
                                     (unsigned long)self.added.count, self.added.count == 1 ? @"" : @"s"]];
    }
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath
{
    return indexPath.section == TDSectionAdded && self.added.count > 0 && !self.busy;
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle
 forRowAtIndexPath:(NSIndexPath *)indexPath
{
    if (editingStyle != UITableViewCellEditingStyleDelete || ![self tableView:tableView canEditRowAtIndexPath:indexPath]) return;
    NSDictionary *item = self.added[indexPath.row];
    [self removePaths:@[item[@"path"]] title:[NSString stringWithFormat:@"Remove “%@”?", item[@"name"]]];
}

@end
