// The program that the engine starts for its own processes: those that draw pages, the one for the graphics card, the one for the net.
#include "include/cef_app.h"
#include "include/cef_render_process_handler.h"
#include "include/cef_v8.h"
#include "shared.h"
#include "include/cef_task.h"
#include <fcntl.h>
#include <functional>
#include <map>
#include <stdlib.h>
#include <string>
#include <sys/mman.h>
#include <sys/resource.h>
#include <unistd.h>
#include <vector>

static const Shared *shared;

/// post(name, value): sends to the app. Only code that gets this function can use it.
class Post : public CefV8Handler {
public:
	explicit Post(bool from_page) : from_page(from_page) {}
	bool Execute(const CefString &, CefRefPtr<CefV8Value>, const CefV8ValueList &args, CefRefPtr<CefV8Value> &, CefString &problem) override {
		auto context = CefV8Context::GetCurrentContext();
		if (args.empty() || !args[0]->IsString()) {
			problem = "post needs a name";
			return true;
		}
		CefString text = "null";
		if (args.size() > 1) {
			auto json = context->GetGlobal()->GetValue("JSON");
			auto write = json ? json->GetValue("stringify") : nullptr;
			auto made = write && write->IsFunction() ? write->ExecuteFunction(json, {args[1]}) : nullptr;
			if (made && made->IsString())
				text = made->GetStringValue();
		}
		auto message = CefProcessMessage::Create("post");
		auto list = message->GetArgumentList();
		list->SetString(0, args[0]->GetStringValue()), list->SetString(1, text), list->SetBool(2, from_page);
		context->GetFrame()->SendProcessMessage(PID_BROWSER, message);
		return true;
	}
private:
	bool from_page;
	IMPLEMENT_REFCOUNTING(Post);
};

// Scroll bars as on a Mac. The one of the page itself is drawn by the engine, over the page. What a site wants for its own comes first.
static const char *const BARS = "{const s=new CSSStyleSheet();s.replaceSync('@layer pacific{*{scrollbar-color:auto!important}OWN::-webkit-scrollbar{width:12px;height:12px;background:transparent}"
	"::-webkit-scrollbar-thumb{background:rgba(128,128,128,.55);border-radius:6px;border:2.5px solid transparent;background-clip:padding-box}::-webkit-scrollbar-thumb:hover{background-color:rgba(128,128,128,.85)}"
	"::-webkit-scrollbar-corner{background:transparent}ROOT}');document.adoptedStyleSheets.push(s)}";

/// Tells the engine that the page has drawn something of its own.
class Painted : public CefV8Handler {
	bool Execute(const CefString &, CefRefPtr<CefV8Value>, const CefV8ValueList &, CefRefPtr<CefV8Value> &, CefString &) override {
		CefV8Context::GetCurrentContext()->GetFrame()->SendProcessMessage(PID_BROWSER, CefProcessMessage::Create("painted"));
		return true;
	}
	IMPLEMENT_REFCOUNTING(Painted);
};

struct Later : public CefTask {
	std::function<void()> what;
	explicit Later(std::function<void()> f) : what(std::move(f)) {}
	void Execute() override { what(); }
	IMPLEMENT_REFCOUNTING(Later);
};

class App : public CefApp, public CefRenderProcessHandler, public CefLoadHandler {
	struct Own { std::vector<std::string> scripts; bool post = false; };
	std::map<int, Own> pages;
	std::map<std::string, CefRefPtr<CefV8Value>> documents; // of each frame, the one that has the scripts
	CefRefPtr<CefRenderProcessHandler> GetRenderProcessHandler() override { return this; }
	CefRefPtr<CefLoadHandler> GetLoadHandler() override { return this; }
	void OnBrowserCreated(CefRefPtr<CefBrowser> b, CefRefPtr<CefDictionaryValue> extra) override {
		Own own;
		if (extra) {
			own.post = extra->GetBool("post");
			if (auto all = extra->GetList("scripts"))
				for (size_t n = 0; n < all->GetSize(); n++)
					own.scripts.push_back(all->GetString(n).ToString());
		}
		pages[b->GetIdentifier()] = own;
	}
	void OnBrowserDestroyed(CefRefPtr<CefBrowser> b) override { pages.erase(b->GetIdentifier()); }
	static void run(CefRefPtr<CefV8Context> context, const std::string &code, bool with_post) {
		CefRefPtr<CefV8Value> made;
		CefRefPtr<CefV8Exception> problem;
		if (!context->Eval(with_post ? "(function(post){" + code + "\n})" : code, "", 1, made, problem)) {
			if (getenv("PACIFICWEB_CONSOLE") && problem)
				fprintf(stderr, "PacificWeb: a script has a mistake: %s\n", problem->GetMessage().ToString().c_str());
			return;
		}
		if (with_post && made && made->IsFunction())
			made->ExecuteFunction(nullptr, {CefV8Value::CreateFunction("post", new Post(false))});
	}
	void scripts(CefRefPtr<CefBrowser> b, CefRefPtr<CefFrame> f, CefRefPtr<CefV8Context> context, char when) {
		auto it = pages.find(b->GetIdentifier());
		if (it == pages.end())
			return;
		for (auto &s : it->second.scripts)
			if (s.size() > 2 && s[0] == when && (s[1] == 'A' || f->IsMain()))
				run(context, s.substr(2), true);
	}
	void OnContextCreated(CefRefPtr<CefBrowser> b, CefRefPtr<CefFrame> f, CefRefPtr<CefV8Context> context) override {
		if (shared) {
			int n = shared->identity[b->GetIdentifier() % sizeof shared->identity] & 7;
			auto &s = shared->scripts[n];
			if (uint32_t length = s.length)
				run(context, std::string(s.script, length), false);
		}
		begin(b, f, context);
	}
	void OnContextReleased(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame> f, CefRefPtr<CefV8Context>) override { documents.erase(f->GetIdentifier().ToString()); }
	/// A window that a page opens keeps its context when the empty document in it gives way to the first real one, a moment after this is called.
	void OnLoadStart(CefRefPtr<CefBrowser> b, CefRefPtr<CefFrame> f, TransitionType) override {
		CefRefPtr<App> me = this;
		CefPostTask(TID_RENDERER, new Later([me, b, f] { me->look_again(b, f); }));
	}
	void look_again(CefRefPtr<CefBrowser> b, CefRefPtr<CefFrame> f) {
		auto context = f->IsValid() ? f->GetV8Context() : nullptr;
		if (!context || !context->Enter())
			return;
		auto it = documents.find(f->GetIdentifier().ToString());
		auto now = context->GetGlobal()->GetValue("document");
		if (it != documents.end() && now && !now->IsSame(it->second))
			begin(b, f, context);
		// An identity can keep Chromium's own window.chrome out with an empty one. That goes as well now.
		run(context, "{const d=Object.getOwnPropertyDescriptor(window,'chrome');if(d&&d.get)delete window.chrome}", false);
		context->Exit();
	}
	void begin(CefRefPtr<CefBrowser> b, CefRefPtr<CefFrame> f, CefRefPtr<CefV8Context> context) {
		documents[f->GetIdentifier().ToString()] = context->GetGlobal()->GetValue("document");
		if (shared) {
			if (shared->bars) {
				std::string bars = BARS;
				bars.replace(bars.find("ROOT"), 4, f->IsMain() ? "html::-webkit-scrollbar,body::-webkit-scrollbar{display:none}" : "");
				bars.replace(bars.find("OWN"), 3, f->IsMain() ? "html,body{scrollbar-width:auto!important}" : "");
				run(context, bars, false);
			}
		}
		if (f->IsMain()) {
			CefRefPtr<CefV8Value> made;
			CefRefPtr<CefV8Exception> problem;
			if (context->Eval("(function(painted){new PerformanceObserver((l,o)=>{o.disconnect();painted()}).observe({type:'paint',buffered:true})})", "", 1, made, problem) && made && made->IsFunction())
				made->ExecuteFunction(nullptr, {CefV8Value::CreateFunction("painted", new Painted)});
		}
		auto it = pages.find(b->GetIdentifier());
		if (it != pages.end() && it->second.post) {
			auto own = CefV8Value::CreateObject(nullptr, nullptr);
			own->SetValue("post", CefV8Value::CreateFunction("post", new Post(true)), V8_PROPERTY_ATTRIBUTE_READONLY);
			context->GetGlobal()->SetValue("pacific", own, V8_PROPERTY_ATTRIBUTE_DONTENUM);
		}
		scripts(b, f, context, 'S');
	}
	void OnLoadEnd(CefRefPtr<CefBrowser> b, CefRefPtr<CefFrame> f, int) override {
		look_again(b, f);
		auto context = f->GetV8Context();
		if (context && context->Enter())
			scripts(b, f, context, 'E'), context->Exit();
	}
	void OnFocusedNodeChanged(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame> f, CefRefPtr<CefDOMNode> node) override {
		if (!f)
			return;
		auto message = CefProcessMessage::Create("field");
		message->GetArgumentList()->SetBool(0, node && node->IsEditable());
		f->SendProcessMessage(PID_BROWSER, message);
	}
	IMPLEMENT_REFCOUNTING(App);
};

// Each process of the engine is a copy of one that has come this far, so what is open here stays readable inside the sandbox.
__attribute__((no_stack_protector)) int main(int count, char **words) {
	// A page that crashes says so at once. Otherwise its whole memory, with what was on the page, is written to the disk first. 1 is how the kernel is told that.
	const rlimit none = {1, 1};
	setrlimit(RLIMIT_CORE, &none);
	if (const char *path = getenv("PACIFICWEB_SHARED")) {
		int file = open(path, O_RDONLY | O_CLOEXEC);
		void *at = file < 0 ? MAP_FAILED : mmap(nullptr, sizeof(Shared), PROT_READ, MAP_SHARED, file, 0);
		if (at != MAP_FAILED)
			shared = (const Shared *)at;
		if (file >= 0)
			close(file);
	}
	return CefExecuteProcess(CefMainArgs(count, words), new App, nullptr);
}
