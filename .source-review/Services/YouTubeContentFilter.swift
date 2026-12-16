import Foundation
import WebKit

/// Native WKWebView adaptation of safe ClearViewBlocker concepts.
/// Deliberately excludes YouTube/googlevideo media blocking rules because they can break playback.
enum YouTubeContentFilter {
    static let identifier = "EQApp.ClearView.SafeDomains.v1"

    /// WKContentRuleList uses WebKit's content-blocker JSON schema (not Chrome DNR JSON).
    /// Only known third-party ad/tracker hostnames are blocked. YouTube media endpoints are untouched.
    static let encodedRules = #"""
    [
      {"trigger":{"url-filter":"^https?://([^/]+\\.)*(doubleclick\\.net|googlesyndication\\.com|googleadservices\\.com|adservice\\.google\\.com|adservice\\.google\\.cn|2mdn\\.net|amazon-adsystem\\.com|adnxs\\.com|adsrvr\\.org|criteo\\.com|criteo\\.net|rubiconproject\\.com|pubmatic\\.com|openx\\.net|casalemedia\\.com|indexww\\.com|smartadserver\\.com|taboola\\.com|outbrain\\.com|scorecardresearch\\.com|quantserve\\.com|moatads\\.com|zedo\\.com|serving-sys\\.com|yieldmo\\.com|adform\\.net|advertising\\.com)(/|$)"},"action":{"type":"block"}}
    ]
    """#

    /// Cosmetic filtering only: hides common ad cards/overlays, not in-stream video ads.
    static func cosmeticScript(enabled: Bool) -> String {
        script.replacingOccurrences(of: "apply(true);", with: "apply(\(enabled ? "true" : "false"));")
    }

    private static let script = #"""
    (function(){
      const styleId = 'eqapp-clearview-cosmetics';
      const css = [
        'ytd-ad-slot-renderer',
        'ytd-promoted-sparkles-web-renderer',
        'ytd-display-ad-renderer',
        'ytd-promoted-video-renderer',
        'ytd-in-feed-ad-layout-renderer',
        '#player-ads',
        '.ytp-ad-overlay-container',
        '.ytp-ad-overlay-image',
        '.ytp-ad-overlay-slot'
      ].join(',') + '{display:none!important;visibility:hidden!important;pointer-events:none!important}';
      let enabled=true;
      function apply(value){
        enabled=!!value;
        let style=document.getElementById(styleId);
        if(enabled){
          if(!style && document.documentElement){style=document.createElement('style');style.id=styleId;style.textContent=css;document.documentElement.appendChild(style);}
        }else if(style){style.remove();}
      }
      window.__eqappClearViewToggle=apply;
      apply(true);
      const observer=new MutationObserver(function(){apply(enabled);});
      observer.observe(document,{childList:true,subtree:true});
    })();
    """#
}
