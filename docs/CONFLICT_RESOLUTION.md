# Conflict review

MiniHub serializes writes within the workspace and checks the operation UUID and expected revision. The client writes its queue atomically before sending. A matching value on pull acknowledges an edit, including when the previous response was lost. A differing revision blocks only the affected record.

In **Zapisi i konflikti** open the flagged item. Inspect the server version and the pending version. Keep the server value to clear the edit or explicitly prepare the device value against the displayed revision. A second change invalidates a stale decision. A fresh operation UUID accompanies a rebase. A subsequent sync is necessary when automatic sync is off. The Apple replica archives decisions locally. Completed imported match and mode results cannot be rewritten. Tombstones require explicit deletion. Removing an individual related record can leave dangling references which will prevent export.

In the controller, **Manage profiles** retains the typed name in memory during a conflict. Review it on the newer server profile before pressing Save again. A deleted profile cannot be silently revived. Browser drafts do not survive closing the tab.

If two offline games diverge, a controller can open a separate practice match at an earlier saved revision and enter different moves. The original remains intact. Automatic reconciliation of offline event trees is pending.
