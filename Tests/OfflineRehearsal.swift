// Only the packaged, offline fixture. All key events are synthetic DOM events.
// The offscreen windows have their own appearance and no persistent website data.
import AppKit
import WebKit

@MainActor final class RenderTests: NSObject, WKNavigationDelegate {
    let jobs: [(name: String, width: Int, height: Int, appearance: NSAppearance.Name)] = [
        ("light", 1200, 820, .aqua), ("dark", 1200, 820, .darkAqua),
        ("narrow", 375, 1480, .aqua), ("tablet", 800, 960, .darkAqua), ("sample", 1136, 800, .darkAqua)
    ]
    let base = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    var window: NSWindow!
    var web: WKWebView!
    var index = 0
    let file = URL(fileURLWithPath: "build/Key Cosplay.app/Contents/Resources/chat.html")

    func start() {
        guard index < jobs.count else { print("PASS Chat rehearsal render suite"); exit(0) }
        let job = jobs[index]
        let rect = NSMakeRect(0, 0, CGFloat(job.width), CGFloat(job.height))
        let config = WKWebViewConfiguration()
        config.websiteDataStore = WKWebsiteDataStore.nonPersistent()
        config.mediaTypesRequiringUserActionForPlayback = .all
        window = NSWindow(contentRect: rect, styleMask: [.borderless,.nonactivatingPanel], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: job.appearance)
        web = WKWebView(frame: rect, configuration: config)
        web.appearance = window.appearance
        window.contentView = web
        web.navigationDelegate = self
        web.loadFileURL(file, allowingReadAccessTo: file.deletingLastPathComponent())
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.request.url?.standardizedFileURL == file.standardizedFileURL ? .allow : .cancel)
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        print("Load failed", error)
        exit(1)
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            do {
                try await Task.sleep(for: .milliseconds(300))
                let job = jobs[index]
                let dark = job.appearance == .darkAqua ? "true" : "false"
                let sample = job.name == "sample" ? "true" : "false"
                let test = #"""
                (() => {
                  const check = (condition, msg) => { if (!condition) throw Error(msg) }
                  const image = document.querySelector('img');
                  const prefersDark = matchMedia('(prefers-color-scheme: dark)').matches;
                  check(image.complete && image.naturalWidth === 1024, 'Jade icon missing');
                  check(document.forms.length === 0, 'unexpected submission route');
                  check(prefersDark === \#(dark), 'wrong appearance');
                  check(document.documentElement.scrollWidth <= innerWidth, 'horizontal overflow');
                  const fields = Array.from(document.querySelectorAll('.editor'));
                  check(fields.length === 2 && fields[0].tagName === 'TEXTAREA' && fields[1].isContentEditable, 'missing editor');
                  check(!fields.some(f=>document.activeElement===f), 'unwanted autofocus');
                  const resetBtn = document.getElementById('reset');
                  const text = "Here's a café.  👋🏽\n\n\tprint(\"Hello!\")";
                  for (const [i,f] of fields.entries()) {
                    const section = f.closest('section');
                    f.focus();
                    check(document.activeElement===f,'could not focus '+i);
                    if (i===0) f.value = text; else f.textContent = text;
                    f.dispatchEvent(new Event('input'));
                    const preview = section.querySelector('pre').textContent;
                    check(preview === "Here's·a·café.··👋🏽↵\n↵\n⇥print(\"Hello!\")", 'whitespace '+i);
                    check(section.querySelector('.hint').hidden,'hint shown over content');
                    const key = (key) => f.dispatchEvent(new KeyboardEvent('keydown',{key, bubbles:true, cancelable:true}));
                    check(!key('Enter') && key('Tab') && key('v'), 'key handlers '+i);
                    check([...section.querySelectorAll('strong')].every(c=>c.textContent==='1'), 'counters '+i);
                    const optionReturn = new KeyboardEvent('keydown',{key:'Enter', altKey:true, bubbles:true, cancelable:true});
                    check(optionReturn.altKey && !f.dispatchEvent(optionReturn) && optionReturn.defaultPrevented, 'Option Enter prevention '+i);
                    check(section.querySelector('.enter').textContent==='2' && section.querySelector('.tab').textContent==='1', 'Option Enter count '+i);
                    check([...fields[1-i].closest('section').querySelectorAll('strong')].every(c=>c.textContent==='0'), 'crosstalk');
                    f.blur();
                    resetBtn.click();
                    check([...document.querySelectorAll('strong')].every(c=>c.textContent==='0' && !c.classList.contains('hit')),'reset counters');
                    check([...document.querySelectorAll('pre')].every(pre=>pre.textContent==='') && !fields[0].value && !fields[1].innerText && !section.querySelector('.hint').hidden, 'reset contents');
                  }
                  if (\#(sample)) {
                    fields[0].value=text; fields[0].dispatchEvent(new Event('input'));
                    fields[0].focus();
                  }
                  scrollTo(0,0);
                })()
                """#
                _ = try await web.evaluateJavaScript(test)
                print("PASS", job.name, "both fields, focus, whitespace, Return, Option-Return, Tab and reset")
                try await Task.sleep(for: .milliseconds(160))
                let config = WKSnapshotConfiguration()
                config.snapshotWidth = NSNumber(value: job.width)
                let image = try await web.takeSnapshot(configuration: config)
                let output = base.appendingPathComponent("build/Previews/chat-\(job.name).png")
                let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
                try bitmap.representation(using: .png, properties: [:])!.write(to: output)
                print(output.lastPathComponent, bitmap.pixelsWide, bitmap.pixelsHigh)
                index += 1
                web.navigationDelegate = nil
                window.contentView = nil
                window = nil
                web = nil
                start()
            } catch { print("Test failed", error); exit(1) }
        }
    }
}
guard FileManager.default.fileExists(atPath: "build/Key Cosplay.app/Contents/Resources/chat.html") else {
    print("Run make build first.")
    exit(1)
}
try FileManager.default.createDirectory(atPath: "build/Previews", withIntermediateDirectories: true)
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let render = MainActor.assumeIsolated { RenderTests() }
DispatchQueue.main.async { render.start() }
DispatchQueue.main.asyncAfter(deadline: .now() + 35) { print("Timed out");exit(2) }
app.run()
