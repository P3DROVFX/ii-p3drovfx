.pragma library

// Heavy descendants use asynchronous Loaders, so waiting for the outer width
// animation only creates a visible blank area. A resident dashboard can warm
// them while hidden; a cold dashboard must start them at the open request.
function canActivateDeferredContent(sidebarOpen, keepWarm) {
    return keepWarm || sidebarOpen;
}

function nextDeferredContentReady(currentReady, sidebarOpen, keepWarm) {
    return currentReady || canActivateDeferredContent(sidebarOpen, keepWarm);
}

function shouldQueueEntranceAnimations(enabled, sidebarOpen) {
    return enabled && sidebarOpen;
}

function canTriggerEntranceAnimations(pending, enabled, sidebarOpen, sidebarAnimating) {
    return pending && enabled && sidebarOpen;
}

// Activating a bottom-group widget while the sidebar is already settled
// (expanding the group, or switching to another tab): create it synchronously
// in one pass instead of incubating it over several frames (the staged pop-in
// users see as loading lag). Cold opens and activations during the sidebar
// slide stay asynchronous so their surrounding animation never blocks on
// widget creation.
function shouldCreateSynchronouslyWhenSettled(armed, sidebarOpen, sidebarAnimating) {
    return armed && sidebarOpen && !sidebarAnimating;
}
