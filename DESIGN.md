---
name: Sonar
description: A native VPN control in sky blue, glass blue and porcelain.
colors:
  sky: "#5BC4ED"
  blue: "#3279F5"
  blue-deep: "#1466D8"
  canvas: "#EEF2F7"
  ink: "#152332"
  muted: "#526478"
  line: "#DCE4ED"
  white: "#FFFFFF"
  success: "#16764E"
  failure: "#B32C47"
typography:
  timer:
    fontFamily: "Jost"
    fontSize: "62px"
    fontWeight: 400
    lineHeight: 1.1
    letterSpacing: "-1.5px"
    fontFeature: "tnum"
  title:
    fontFamily: "Jost"
    fontSize: "30px"
    fontWeight: 400
    lineHeight: 1.15
  item:
    fontFamily: "Jost"
    fontSize: "16px"
    fontWeight: 500
  body:
    fontFamily: "Jost"
    fontSize: "15px"
    lineHeight: 1.5
  hint:
    fontFamily: "Jost"
    fontSize: "13px"
    lineHeight: 1.35
rounded:
  connection-card: "28px"
  settings-group: "24px"
  panel: "42px"
  desktop: "36px"
spacing:
  tight: "6px"
  control: "10px"
  standard: "16px"
  page: "24px"
  section: "30px"
components:
  channel-card:
    textColor: "{colors.white}"
    rounded: "{rounded.connection-card}"
    padding: "22px"
  settings-group:
    backgroundColor: "{colors.white}"
    textColor: "{colors.ink}"
    rounded: "{rounded.settings-group}"
  connection-action:
    textColor: "{colors.ink}"
    typography: "{typography.item}"
    padding: "12px 24px"
---

# Design System: Sonar

## Overview

The user's December 2 reference, Vepeen by Appwill Design, replaces the earlier dark-drop direction. Sonar keeps its name, bundled Jost, actual VPN controls and Russian copy. Sky-blue connection headers, a huge white session timer, a glass-blue power button seated in a white ring, porcelain panels and floating bottom pills define the new world. The reference's countries, paid plans and subscription marketing are not product requirements.

Source authority is `lib/sonar/sonar_style.dart`, `sonar_home_view.dart`, `sonar_sphere.dart`, `sonar_settings.dart`, `sonar_channels.dart` and the selected light theme in `lib/core/theme/app_theme.dart`. The source reference is `docs/reference/vepeen-reference.png`.

## Colors

Sky and Blue form the primary material palette. The header gradient uses #399BC6 through #278BDC to #3279F5 so large white timer and bold state text retain at least 3:1 contrast. Canvas is the pale body and settings ground; White is the rounded panel material. Ink and Muted supply readable text on light surfaces. White identifies the timer and transfer figures on blue. Blue Deep carries native actions and focus. Success and Failure are dark enough for measured latency text on light surfaces; state is always also written explicitly.

`sonarGlass` remains a compatibility helper, now drawing white rounded channel/settings rows, with pale blue fill and a blue boundary when selected. The main connection card uses its own aqua-to-deep-blue gradient with #1466D8 to #2B6FCC behind white measurements and an offset, softly blurred shadow. It contains actual channel and traffic data, never invented geography.

## Typography

Jost is already bundled; all primary text follows the native text scaler. The session timer uses tabular figures at 62 logical pixels, reducing to 38 before enlarged system scaling so the complete `HH:MM:SS` remains visible. Home state uses 20 with bold weight; the connection-card title uses 25; common item, body and hint sizes are in frontmatter. Native app-bar identity uses 22. Titles and descriptions wrap instead of truncating essential actions.

## Layout

Mobile starts with the blue header, timer and connection state. A 176-pixel white power ring straddles the blue/light seam. Channel/traffic card, routing control and session totals follow in a single scroll surface. Body insets are 24 logical pixels. A fixed blue fade behind four native pill controls keeps Home, channels, routing toggle and Settings accessible. Scroll content reserves bottom safe-area and navigation space.

At 800 logical pixels the connection hero and route/telemetry rail form two flexible columns within a maximum 1100-pixel composition, with 32-pixel outer insets and 36-pixel outer corners. The desktop ring is 220 pixels. This is a separate wide composition, not a phone screen stretched across the window.

Channel selection is a light native bottom sheet with a 90%-height cap and a scrollable list. It lists actual configured channels and available protocol names; real ping values accompany each row. Group and automatic choices retain their existing behavior.

## Elevation & Depth

The power button uses layered radial blue light, a restrained top reflection, a white ring and a shadow offset 9 pixels downward with 16-pixel blur. The traffic card has a 12-pixel downward offset and 22-pixel blur. No backdrop filters or continuous decorative painters run. Connecting alone uses a native progress arc; reduced motion uses a still arc. Ink and native Material focus/hover affordances remain visible.

## Shapes

The palette uses generous rounded materials: 42-pixel home panel corners, 28-pixel connection card, 24-pixel settings groups and pill-shaped navigation/routing controls. The power control and channel icons are circular. Native icon controls retain at least 48 logical pixels of interactive area.

## Components

**Connection.** Real state controls connect, disconnect, stop pending attempts and retry. The glass power control mirrors the explicitly labelled native action below. The decorative duplicate is excluded from semantics; the action label remains accessible. Temporary non-tappable states disable both controls.

**Connection card.** Channel heading and available ping come from `SonarHomeData`. Download/upload use live rates only when connected; offline measurements show an em dash. The entire card opens existing channel selection when available.

**Routing.** Two native text-button options choose smart routing or all-through routing. An explanation spells out the existing Russian-site exception. The lightning navigation pill toggles the same real preference.

**Session.** Elapsed time, latency and totals stay factual. Missing or disconnected values use empty-state copy. The clock stops at zero outside connected state.

**Settings.** White rounded groups, native rows/switches and actual updater actions preserve existing configuration behavior. The chosen light native theme carries the new system into inherited pages and overlays.

## Do's and Don'ts

- Preserve the user's explicit reference, the Sonar brand and native controls together.
- Keep manual disconnect/stop accessible and subordinate all recovery to that intent.
- Support text scaling, scrolling, focus, selected/disabled semantics and reduced motion.
- Treat PNG widget fixtures as synthetic visual evidence, not proof of installed VPN connectivity.
- Never invent countries, server counts, prices, subscription plans or successful connectivity.
- Do not restore the superseded dark pearl-drop visual world as a compromise.
- Do not promise uninterrupted active calls when changing VPN channels.
