# Pietro patch (isolated, reapply on each upstream Beta)
- Liquid Glass section enabled, reduced to: Remove Shine Everywhere
  (SBDisableSpecularEverywhere + SBDisableSpecularEverywhereUsingLSSAssertion),
  Remove Clear Glass Shadows (SBExcludeAllClearGlassShadows),
  Flat App Icons (SBUseFlatIconsEverywhere),
  Disable Outer Refraction (SolariumDisableOuterRefraction),
  Remove Glass Borders (UISolariumFloatingContentViewUnfocusedBorderOpacity = 0;
  numeric key special-cased in preference_switches, Restore removes/restores it).
  Refraction/border keys from Glasser (lara-f2, AGPL-3.0).
- Freeze Clock Second Hand section (SBDisableClockIconSecondsHand).
- Home hero card replaced by compact version/device line; Packages/Sources
  quick-action buttons removed (they duplicate the tab bar), Tools kept.
  Home title shows "Scimmietta" (visible title only; bundle ID and installed
  display name unchanged, so install-over keeps working).
Mechanism: Cyanide preference switches (.GlobalPreferences.plist via
preference_switches), persistent until restored, respring to apply.
