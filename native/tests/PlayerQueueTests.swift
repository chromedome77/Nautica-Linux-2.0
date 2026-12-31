import PacificNativeKit
import FoundationEssentials

@main struct PlayerLibraryTests {
    static func main() throws {
        precondition(YouTubeMusic.search("  North & 雪? ")=="https://music.youtube.com/search?q=North%20%26%20%E9%9B%AA%3F")
        precondition(YouTubeMusic.search("   ")==nil)
        let url="https://music.youtube.com/watch?v=abc12345_X-"
        for link in ["https://youtu.be/abc12345_X-?si=tracking","https://www.youtube.com/watch?v=abc12345_X-&list=test",url] {
            precondition(YouTubeMusic.track(link)==url)
        }
        for link in ["https://music.youtube.com.evil/watch?v=abc12345_X-","https://u@youtu.be/abc12345_X-",
                     "https://youtu.be/abc12345_X%2F","http://youtu.be/abc12345_X-","https://youtube.com/watch?v=oops",url+"\tbad"] {
            precondition(YouTubeMusic.track(link)==nil)
        }
        let root=CommandLine.arguments[1]
        let db=PlayerLibrary(root),concurrent=PlayerLibrary(root)
        db.queue.links[url]="North & Snow"
        db.queue.arrange(["shared",url,"new","local"])
        db.queue.remove("new")
        db.queue.arrange(["local",url])
        try db.save(playlist:true)
        db.settings.palette[0]=0x812235
        db.settings.mix=[-34,6,1,-2]
        db.settings.visual=2
        db.settings.room="hall"
        try db.save()
        let restored=PlayerLibrary(root)
        precondition(restored.queue.visible(["new","local"])==["local",url])
        precondition(restored.queue.visible(["local","shared","new","later"])==["shared","local",url,"later"])
        precondition(restored.settings.palette[0]==0x812235 && restored.settings.mix==[-34,6,1,-2] && restored.settings.visual==2 && restored.settings.room=="hall")
        do {try concurrent.save(playlist:true);fatalError("stale write")} catch PreferenceError.conflict {}
        restored.queue.remove(url)
        try restored.save(playlist:true)
        precondition(PlayerLibrary(root).queue.links.isEmpty)
        print("Player links, ordering, delayed shared tracks, removals, settings, restart and conflict checks passed.")
    }
}
