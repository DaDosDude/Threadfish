import QtQuick 2.0
import Sailfish.Share 1.0

// System share sheet (Sailfish OS 4.2+). Loaded on demand; if the module is
// missing the app falls back to copying the link.
ShareAction {
    mimeType: "text/x-url"
    function shareLink(url, title) {
        resources = [{ "type": "text/x-url", "status": url, "linkTitle": title || url }]
        trigger()
    }
}
