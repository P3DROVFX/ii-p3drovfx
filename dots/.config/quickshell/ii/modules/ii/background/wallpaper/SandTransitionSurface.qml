import QtQuick
import SandTransition

// Loaded by URL from TransitionImage: when the optional SandTransition plugin
// is not installed this file fails to compile and TransitionImage falls back
// to crossfade. Keep every `import SandTransition` behind such a Loader.
SandTransitionItem {
    id: surface
}
