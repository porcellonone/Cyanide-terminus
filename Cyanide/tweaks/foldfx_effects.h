//
//  foldfx_effects.h
//  Cyanide
//
//  Copyright (C) 2026 George Barnes (ossieandco), https://github.com/ossieandco
//  Part of Cyanide, licensed under AGPL-3.0. See LICENSE.
//
//  What PlsDontCrack does to an icon while an iPhone Duo is folded. Plain maths, for
//  foldfx.m, the preview and the tests.
//
//  An icon is where it is from the hinge: `a` points across, positive on one half
//  and negative on the other, and `b` runs along the hinge from the middle of the
//  screen. `s` goes from 0 (the phone is flat, every icon in its place) to 1 (about
//  to close). At 0 every effect has to be exactly nothing.
//

#ifndef foldfx_effects_h
#define foldfx_effects_h

#import <QuartzCore/QuartzCore.h>

typedef struct {
    double a, b;            // the icon's middle
    double w, h;            // its size
    double halfA, halfB;    // from the hinge, or the middle, to the screen's edges
    double column;          // how wide a column of icons is
} FoldPlace;

enum { FOLD_WINGS, FOLD_POPUP, FOLD_ORIGAMI, FOLD_SEAM, FOLD_DEAL, FOLD_CURTAIN, FOLD_RIPPLE, FOLD_DEPTH, FOLD_COUNT };

typedef struct { const char *name, *about; } FoldEffect;

static const FoldEffect kFoldEffects[FOLD_COUNT] = {
    [FOLD_WINGS]   = { "Wings",         "Both halves lift off the hinge, curling at the tips" },
    [FOLD_POPUP]   = { "Pop-Up Book",   "Icons stand up from the page, one row of paper after another" },
    [FOLD_ORIGAMI] = { "Origami",       "Columns crease into a zigzag and close like a paper fan" },
    [FOLD_SEAM]    = { "Into the Fold", "Icons stretch and slip into the crease, and pour out again" },
    [FOLD_DEAL]    = { "Deal",          "Icons are gathered into two decks and dealt back to their places" },
    [FOLD_CURTAIN] = { "Curtain",       "Icons swing aside like a stage curtain" },
    [FOLD_RIPPLE]  = { "Ripple",        "A wave rolls out from the hinge and lifts each icon as it passes" },
    [FOLD_DEPTH]   = { "Depth",         "A calm one: icons lean towards the hinge and sink back" },
};

static inline double fold_clamp(double x) { return x < 0 ? 0 : x > 1 ? 1 : x; }
static inline double fold_smooth(double x) { x = fold_clamp(x); return x * x * (3 - 2 * x); }
static inline double fold_in(double x) { x = fold_clamp(x); return x * x; }
// An icon's own time when they don't all start together: `wait` from 0 (first) to 1.
static inline double fold_turn(double s, double wait, double spread) { return fold_clamp(s * (1 + spread) - spread * fold_clamp(wait)); }
// Always the same "random" number, -1 to 1, for a place.
static inline double fold_random(const FoldPlace *p, int which)
{
    const double x = sin(floor(p->a) * 12.9898 + floor(p->b) * 78.233 + which * 37.719) * 43758.5453;
    return 2 * (x - floor(x)) - 1;
}

// Put `m`, which works on the layer around its middle, at (a, b) and seen from in
// front of the hinge. The result is for the layer's transform, so it is relative to
// where the layer is.
static inline CATransform3D fold_seen(const FoldPlace *p, CATransform3D m, double a, double b, double z)
{
    CATransform3D eye = CATransform3DIdentity;
    eye.m34 = -1 / (2.2 * fmax(p->halfA, p->halfB));
    m = CATransform3DConcat(m, CATransform3DMakeTranslation(a, b, z));
    m = CATransform3DConcat(m, eye);
    m = CATransform3DConcat(m, CATransform3DMakeTranslation(-p->a, -p->b, 0));
    return m;
}

static inline CATransform3D fold_transform(int effect, double s, const FoldPlace *p, double *alpha)
{
    const double side = p->a < 0 ? -1 : 1, far = fold_clamp(fabs(p->a) / p->halfA), along = p->b / p->halfB;
    *alpha = 1;
    if (s <= 0) return CATransform3DIdentity;
    s = pow(fmin(s, 1), 0.8);     // so the first degrees already show
    switch (effect) {
        case FOLD_WINGS: {
            // Turn the half about the hinge. The tips are a little ahead: the angle
            // grows on the way out, and so does the arc the icon has travelled.
            const double turn = 1.35 * fold_smooth(s) + 0.10 * sin(M_PI * s), curl = 0.45 * fold_smooth(s) * far;
            const double angle = turn + curl, mean = turn + curl / 2, r = fabs(p->a);
            CATransform3D m = CATransform3DMakeRotation(-side * angle, 0, 1, 0);
            *alpha = 1 - fold_smooth((s - 0.78) / 0.22);
            return fold_seen(p, m, side * r * cos(mean), p->b, r * sin(mean));
        }
        case FOLD_POPUP: {
            // Each icon tips over its lower edge, those far from the hinge first.
            const double t = fold_turn(s, 0.75 * (1 - far) + 0.25 * (0.5 - along / 2), 0.9), e = fold_smooth(t);
            const double angle = 1.65 * e;
            CATransform3D m = CATransform3DMakeTranslation(0, -p->h / 2, 0);
            m = CATransform3DConcat(m, CATransform3DMakeRotation(angle, 1, 0, 0));
            m = CATransform3DConcat(m, CATransform3DMakeTranslation(0, p->h / 2, 0));
            m = CATransform3DConcat(m, CATransform3DMakeScale(1 + 0.12 * sin(M_PI * t), 1 + 0.12 * sin(M_PI * t), 1));
            *alpha = 1 - fold_smooth((t - 0.82) / 0.18);
            return fold_seen(p, m, p->a, p->b + 10 * e, 0);
        }
        case FOLD_ORIGAMI: {
            // Every column is a strip of paper; the creases are between them.
            const double angle = 1.42 * fold_smooth(s);
            const long strip = (long)floor(fabs(p->a) / fmax(p->column, 1));
            const double lean = (strip % 2 ? 1 : -1) * side;
            // A widget lies over several strips and only leans a little.
            const double wide = p->w > 1.6 * p->column ? 0.35 : 1;
            CATransform3D m = CATransform3DMakeRotation(lean * angle * wide, 0, 1, 0);
            m = CATransform3DConcat(m, CATransform3DMakeScale(wide < 1 ? cos(angle) / cos(angle * wide) : 1, 1, 1));
            *alpha = 1 - fold_smooth((s - 0.85) / 0.15);
            return fold_seen(p, m, p->a * cos(angle), p->b, 0);
        }
        case FOLD_SEAM: {
            // The nearest go first, thinner and thinner along the way.
            const double t = fold_turn(s, far, 0.8), e = t * t * t;
            CATransform3D m = CATransform3DMakeScale(1 + 1.1 * sin(M_PI * fmin(1, t * 1.05)) * t - 0.55 * e, 1 - 0.94 * fold_smooth(t), 1);
            const double b = p->b * (1 - 0.30 * fold_smooth(t));
            m = CATransform3DConcat(m, CATransform3DMakeRotation(-side * along * 0.5 * sin(M_PI * t), 0, 0, 1));
            *alpha = 1 - fold_smooth((t - 0.88) / 0.12);
            return fold_seen(p, m, p->a * (1 - e), b, 0);
        }
        case FOLD_DEAL: {
            const double order = 0.65 * (along + 1) / 2 + 0.35 * far, t = fold_turn(s, order, 1.1), e = fold_smooth(t);
            const double deckA = side * p->halfA * 0.46, deckB = p->halfB * 0.12;
            // Along an arc, turning once, and not quite straight on the deck.
            const double angle = -side * 2 * M_PI * e + 0.16 * fold_random(p, 1) * e, lift = sin(M_PI * t);
            const double size = fmin(1, 64 / fmax(p->w, 1)), shrink = 1 + (size - 1) * e;
            CATransform3D m = CATransform3DMakeScale(shrink, shrink, 1);
            m = CATransform3DConcat(m, CATransform3DMakeRotation(angle, 0, 0, 1));
            m = CATransform3DConcat(m, CATransform3DMakeRotation(side * 0.55 * lift, 0, 1, 0));
            *alpha = 1 - fold_smooth((s - 0.90) / 0.10);
            return fold_seen(p, m, p->a + (deckA - p->a) * e + 3 * fold_random(p, 2) * e,
                             p->b + (deckB - p->b) * e - 46 * lift + 3 * fold_random(p, 3) * e, 60 * lift + 6 * order * e);
        }
        case FOLD_CURTAIN: {
            // Those at the edge leave first and pull the others along. The lower end
            // of the cloth swings behind.
            const double t = fold_turn(s, 1 - far, 0.7), e = fold_in(t), hang = (along + 1) / 2;
            const double sway = sin(M_PI * t) * (0.35 + 0.65 * hang), gone = p->halfA + p->w - fabs(p->a);
            CATransform3D m = CATransform3DMakeScale(1 - 0.30 * sin(M_PI * t), 1, 1);
            m = CATransform3DConcat(m, CATransform3DMakeRotation(side * 0.75 * sin(M_PI * t), 0, 1, 0));
            m = CATransform3DConcat(m, CATransform3DMakeRotation(side * 0.30 * sway, 0, 0, 1));
            return fold_seen(p, m, p->a + side * (gone * e - 26 * sway * hang), p->b - 14 * sway, 0);
        }
        case FOLD_RIPPLE: {
            const double wave = 1.5 * s - 0.15, d = (hypot(far, 0.35 * along) - wave) / 0.24;
            // Nothing before the wave is there, also at the start.
            const double g = exp(-d * d) * fold_smooth(s / 0.12), passed = fold_smooth((-d - 0.2) / 1.6);
            const double size = 1 + 0.34 * g - 0.34 * passed;
            CATransform3D m = CATransform3DMakeScale(size, size, 1);
            m = CATransform3DConcat(m, CATransform3DMakeRotation(side * 0.95 * d * g, 0, 1, 0));
            *alpha = 1 - 0.92 * passed;
            return fold_seen(p, m, p->a + side * 16 * g, p->b, 40 * g);
        }
        default: {
            const double e = fold_smooth(s);
            CATransform3D m = CATransform3DMakeRotation(side * (0.25 + 0.55 * far) * e, 0, 1, 0);
            *alpha = 1 - 0.75 * fold_in(s);
            return fold_seen(p, m, p->a * (1 - 0.10 * e), p->b * (1 - 0.05 * e), -(90 + 260 * far) * e);
        }
    }
}

#endif /* foldfx_effects_h */
