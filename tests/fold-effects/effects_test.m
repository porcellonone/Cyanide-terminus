// Copyright (C) 2026 George Barnes (ossieandco), https://github.com/ossieandco
// Part of Cyanide, licensed under AGPL-3.0. See LICENSE.
//
// What the fold effects do to icons all over the inner screen, held both ways.
#import <Foundation/Foundation.h>
#import "../../Cyanide/tweaks/foldfx_effects.h"

static int gFailures;
#define CHECK(ok, ...) do { if (!(ok)) { gFailures++; printf("FAIL: "); } else printf("ok:   "); printf(__VA_ARGS__); puts(""); } while (0)

// Where a corner of the icon is seen, from the hinge.
static CGPoint corner(const FoldPlace *p, CATransform3D t, int c)
{
    const double x = (c & 1 ? .5 : -.5) * p->w, y = (c & 2 ? .5 : -.5) * p->h, w = x * t.m14 + y * t.m24 + t.m44;
    return CGPointMake(p->a + (x * t.m11 + y * t.m21 + t.m41) / w, p->b + (x * t.m12 + y * t.m22 + t.m42) / w);
}

int main(void)
{
    double middle[FOLD_COUNT][2] = {{0}};
    for (int e = 0; e < FOLD_COUNT; e++) {
        bool flat = true, finite = true, bounded = true; double jump = 0, left = 0; int moved = 0, icons = 0;
        for (int half = -1; half <= 1; half += 2) for (int i = 0; i < 24; i++) for (int widget = 0; widget < 2; widget++) {
            const FoldPlace p = { half * (70 + 88 * (i % 4)), -250 + 98 * (i / 4), widget ? 148 : 60, widget ? 148 : 60, 475.5, 334.5, 88 };
            double alpha = 0; icons++;
            flat = flat && CATransform3DIsIdentity(fold_transform(e, 0, &p, &alpha)) && alpha == 1;
            CGPoint last[4]; double lastAlpha = 1; for (int c = 0; c < 4; c++) last[c] = corner(&p, CATransform3DIdentity, c);
            const int steps = 720;
            for (int s = 1; s <= steps; s++) {
                const CATransform3D t = fold_transform(e, (double)s / steps, &p, &alpha);
                for (int k = 0; k < 16; k++) finite = finite && isfinite(((const CGFloat *)&t)[k]);
                bounded = bounded && alpha >= 0 && alpha <= 1;
                for (int c = 0; c < 4; c++) {
                    const CGPoint at = corner(&p, t, c);
                    if (fmax(alpha, lastAlpha) > .03) jump = fmax(jump, hypot(at.x - last[c].x, at.y - last[c].y));
                    last[c] = at;
                    if (s == steps / 2 && c == 0) { moved += hypot(at.x - (p.a - p.w / 2), at.y - (p.b - p.h / 2)) > 3 || alpha < .97; if (i == 9 && half > 0 && !widget) { middle[e][0] = at.x; middle[e][1] = at.y; } }
                    // At the end an icon is off the screen or as good as gone.
                    if (s == steps && c == 0 && fabs(at.x) < p.halfA && fabs(at.y) < p.halfB) left = fmax(left, alpha);
                }
                lastAlpha = alpha;
            }
        }
        CHECK(flat, "%s: a flat phone has every icon exactly in its place", kFoldEffects[e].name);
        CHECK(finite && bounded, "and it stays in numbers");
        CHECK(jump < 14, "nothing jumps: a quarter of a degree moves a corner %.1f points at most", jump);
        CHECK(moved > icons * .7, "halfway most icons are on their way (%d of %d)", moved, icons);
        CHECK(left < .3, "at the end nothing is in the way (%.2f)", left);
        for (int o = 0; o < e; o++) if (hypot(middle[o][0] - middle[e][0], middle[o][1] - middle[e][1]) < 1) CHECK(false, "looks like %s", kFoldEffects[o].name);
    }
    return gFailures ? 1 : 0;
}
