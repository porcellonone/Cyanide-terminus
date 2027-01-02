# Pietro patch (isolated, reapply on each upstream Beta)
- Liquid Glass section enabled, reduced to: Remove Shine Everywhere
  (SBDisableSpecularEverywhere + SBDisableSpecularEverywhereUsingLSSAssertion),
  Remove Clear Glass Shadows (SBExcludeAllClearGlassShadows),
  Flat App Icons (SBUseFlatIconsEverywhere).
- Freeze Clock Second Hand section (SBDisableClockIconSecondsHand).
- Home hero card replaced by compact version/device line.
Mechanism: Cyanide preference switches (.GlobalPreferences.plist via
preference_switches), persistent until restored, respring to apply.
