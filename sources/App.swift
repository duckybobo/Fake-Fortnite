import SwiftUI
import WebKit
import GameController

// Feeds the native controller state to the game through navigator.getGamepads()
let padScript = """
(() => {
  let state = null;
  Object.defineProperty(navigator, 'getGamepads', { configurable: true, value: () => [state] });
  window.__pad = d => {
    const was = state;
    if (d && window.__nav) d = window.__nav(d);
    state = d && { id: 'iOS controller', index: 0, connected: true, mapping: 'standard',
      axes: d.a, buttons: d.b.map(v => ({ pressed: v > 0.5, value: v })) };
    if (state && !was) dispatchEvent(new Event('gamepadconnected'));
    if (!state && was && window.setPad) { window.setPad(false); document.body.classList.add('t'); }
  };
})();
"""

// Shrinks the whole interface to fit small screens and shows the touch buttons
let fitScript = """
(() => {
  const short = Math.min(screen.width, screen.height), long = Math.max(screen.width, screen.height);
  const meta = document.querySelector('meta[name=viewport]');
  const minHeight = 560;
  if (meta && short < minHeight) {
    meta.content = 'width=' + Math.round(long * minHeight / short) + ',user-scalable=no,viewport-fit=cover';
    // Smaller map and lower buttons so they do not overlap
    const style = document.createElement('style');
    style.textContent = 'body.t #mm{width:96px;height:96px} body.t #touch{bottom:146px!important}';
    document.head.appendChild(style);
  }
  if (!document.body.classList.contains('pad')) document.body.classList.add('t');
})();
"""

// Lets the controller's sticks move around every menu screen
let navScript = """
(() => {
  const style = document.createElement('style');
  style.textContent = '#menu .nav{outline:4px solid #fff!important;outline-offset:3px;box-shadow:0 0 0 8px #ff3d81!important;opacity:1}';
  document.head.appendChild(style);

  let current = null, key = '', heldDir = '', nextMove = 0, before = [], masked = [];
  const $ = q => document.querySelector(q);
  const items = () => [...document.querySelectorAll('#menu button, #menu input')].filter(e => e.getClientRects().length);
  // Settings screens redraw their buttons, so remember which one was highlighted
  const keyOf = e => e.id || JSON.stringify(e.dataset) + e.className.split(' ')[0];
  const shown = () => ['#tc', '#tk', '#th'].map($).find(e => e && !e.hidden);

  function focus(e) {
    if (current) current.classList.remove('nav');
    current = e;
    if (!e) return;
    key = keyOf(e);
    e.classList.add('nav');
    e.scrollIntoView({ block: 'nearest', inline: 'nearest' });
  }
  function restore() {
    const all = items();
    if (!all.includes(current)) focus(all.find(e => keyOf(e) === key) || $('[data-m].sel:not([hidden])') || all[0]);
    else current.classList.add('nav');
    if (current && !current.getClientRects().length) focus($('.tab.sel'));
  }
  // Nearest control in the direction pushed
  function move(dir) {
    if (current.type === 'range' && (dir === 'left' || dir === 'right')) {
      current.value = +current.value + (dir === 'right' ? 1 : -1) * +current.step;
      current.dispatchEvent(new Event('input', { bubbles: true }));
      return;
    }
    const a = current.getBoundingClientRect(), side = dir === 'left' || dir === 'right';
    const sign = dir === 'right' || dir === 'down' ? 1 : -1;
    let best = null, score = Infinity;
    for (const e of items()) {
      if (e === current) continue;
      const b = e.getBoundingClientRect();
      const ahead = sign * (side ? (b.left + b.right - a.left - a.right) : (b.top + b.bottom - a.top - a.bottom)) / 2;
      if (ahead < 8) continue;
      const gap = side ? Math.max(0, b.top - a.bottom, a.top - b.bottom) : Math.max(0, b.left - a.right, a.left - b.right);
      const off = Math.abs(side ? (b.top + b.bottom - a.top - a.bottom) : (b.left + b.right - a.left - a.right)) / 2;
      if (side && gap > ahead) continue;   // too far above or below to count as sideways
      const s = ahead + gap * 4 + off * 0.3;
      if (s < score) { score = s; best = e; }
    }
    if (best) {
      focus(best);
      if (best.dataset.m) best.click();   // highlighting a mode also selects it
    } else if (!side && shown()) {
      shown().scrollTop += sign * 60;
    }
  }
  const tabTo = step => {
    const tabs = [...document.querySelectorAll('.tab')];
    const i = tabs.findIndex(t => t.classList.contains('sel'));
    const t = tabs[(i + step + tabs.length) % tabs.length];
    t.click(); focus(t);
  };
  addEventListener('touchstart', () => { if (current) current.classList.remove('nav'); }, true);

  // Takes the raw controller state and returns what the game should see
  window.__nav = d => {
    const down = d.b.map(v => v > 0.5), hit = i => down[i] && !before[i];
    const inMenu = document.body.classList.contains('menu');
    const binding = !!$('#tk button.sel[data-p]');
    // A button used in the menu is hidden from the game until it is let go
    masked = masked.map((m, i) => m && down[i]);
    const game = () => ({ a: d.a, b: d.b.map((v, i) => masked[i] ? 0 : v) });
    if (!inMenu || binding) {
      if (current) { current.classList.remove('nav'); if (!inMenu) { current = null; key = ''; } }
      before = down;
      return game();
    }
    masked = down.slice();
    const [lx, ly, , ry] = d.a;
    let dir = down[12] ? 'up' : down[13] ? 'down' : down[14] ? 'left' : down[15] ? 'right' : '';
    if (!dir && Math.max(Math.abs(lx), Math.abs(ly)) > 0.55)
      dir = Math.abs(lx) > Math.abs(ly) ? (lx > 0 ? 'right' : 'left') : (ly > 0 ? 'down' : 'up');
    if ((dir || down.some(Boolean) || Math.abs(ry) > 0.3) && window.setPad) {
      window.setPad(true);
      restore();
    }
    const now = performance.now();
    if (dir && (dir !== heldDir || now >= nextMove)) {
      nextMove = now + (dir !== heldDir ? 400 : 130);
      if (current) move(dir);
    }
    heldDir = dir;
    if (Math.abs(ry) > 0.3 && shown()) shown().scrollTop += ry * 12;
    if (hit(0) && current && current.type !== 'range') { current.click(); if (document.body.classList.contains('menu')) restore(); }
    else if (hit(1)) { const lobby = $('.tab'); if (!lobby.classList.contains('sel')) { lobby.click(); focus(lobby); } else if (!$('#mres').hidden) $('#mres').click(); }
    else if (hit(2)) { if (!$('#mres').hidden) $('#mres').click(); }
    else if (hit(3)) $('#mview').click();
    else if (hit(4)) tabTo(-1);
    else if (hit(5)) tabTo(1);
    else if (hit(9)) { const lobby = $('.tab'); if (!lobby.classList.contains('sel')) { lobby.click(); focus(lobby); } else $('#mplay').click(); }
    before = down;
    return { a: [0, 0, 0, 0], b: d.b.map(() => 0) };
  };
})();
"""

struct Game: UIViewRepresentable {
    func makeCoordinator() -> Controller { Controller() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.addUserScript(
            WKUserScript(source: padScript, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        config.userContentController.addUserScript(
            WKUserScript(source: fitScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        config.userContentController.addUserScript(
            WKUserScript(source: navScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        let web = WKWebView(frame: .zero, configuration: config)
        web.scrollView.isScrollEnabled = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        if let page = Bundle.main.url(forResource: "index", withExtension: "html") {
            web.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        }
        context.coordinator.start(web)
        return web
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

@MainActor
final class Controller: NSObject {
    private weak var web: WKWebView?
    private var link: CADisplayLink?
    private var connected = false

    func start(_ web: WKWebView) {
        self.web = web
        link = CADisplayLink(target: self, selector: #selector(poll))
        link?.add(to: .main, forMode: .common)
    }

    @objc private func poll() {
        guard let controller = GCController.controllers().first(where: { $0.extendedGamepad != nil }),
              let pad = controller.extendedGamepad else {
            if connected {
                connected = false
                web?.evaluateJavaScript("window.__pad && window.__pad(null)", completionHandler: nil)
            }
            return
        }
        if !connected {
            connected = true
            // Stop iOS using the controller's buttons for its own shortcuts
            for element in controller.physicalInputProfile.elements.values {
                element.preferredSystemGestureState = .disabled
            }
        }
        // Same button order as the web "standard" gamepad layout
        let inputs: [GCControllerButtonInput?] = [
            pad.buttonA, pad.buttonB, pad.buttonX, pad.buttonY,
            pad.leftShoulder, pad.rightShoulder, pad.leftTrigger, pad.rightTrigger,
            pad.buttonOptions, pad.buttonMenu, pad.leftThumbstickButton, pad.rightThumbstickButton,
            pad.dpad.up, pad.dpad.down, pad.dpad.left, pad.dpad.right
        ]
        let buttons: [Float] = inputs.map { $0?.value ?? 0 }
        let axes: [Float] = [
            pad.leftThumbstick.xAxis.value, -pad.leftThumbstick.yAxis.value,
            pad.rightThumbstick.xAxis.value, -pad.rightThumbstick.yAxis.value
        ]
        web?.evaluateJavaScript("window.__pad && window.__pad({a:\(axes),b:\(buttons)})", completionHandler: nil)
    }
}

@main
struct RampartYardApp: App {
    var body: some Scene {
        WindowGroup {
            Game().ignoresSafeArea().statusBarHidden(true).hideSystemOverlays()
        }
    }
}

extension View {
    // persistentSystemOverlays only exists on iOS 16 and later
    @ViewBuilder func hideSystemOverlays() -> some View {
        if #available(iOS 16.0, *) {
            persistentSystemOverlays(.hidden)
        } else {
            self
        }
    }
}
