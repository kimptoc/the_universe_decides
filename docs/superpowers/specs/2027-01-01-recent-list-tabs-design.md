# Recent list tabs in List Draw

**Why:** switching between saved lists took several taps: My lists, the list,
and often a question about unsaved changes. It should take one.

**What**

- A sideways-scrolling row of tabs replaces the line with the current list's
  name. It holds the last six lists opened or saved and is remembered.
- Tabs keep their place while switching. A list that has no tab gets one at the
  front, and the least recently used one gives way.
- The current list is highlighted. Deleting a saved list removes its tab.
- The row is hidden until a list has been saved.
- Changes to a named list are saved automatically, so switching never asks.
  Removing its last option keeps the name. If saving fails, the user is told,
  and switching asks before dropping the changes.
- Lists without a name still ask before they are replaced.

**Approaches considered:** a dropdown (two taps), swiping (hard to discover,
clashes with dragging the wheel), a tab for every list (crowded). Recent tabs
were chosen, with automatic saving.

**Not included:** undo for changes saved automatically, reordering tabs by hand.
