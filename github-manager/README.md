# GitHub Manager for Nautica OS

Native includes a separate Swift view in the Native repository under [`native/Swift/Apps/GitHub.swift`](https://github.com/chromedome77/nautica-linux-native/blob/native-0.4/native/Swift/Apps/GitHub.swift). It asks for one repository at a time, starts read-only and uses a host service for scoped Git operations. The standalone Swift version below is for Hybrid and has normal account access.

Build with the current SDK as described below. Open **GitHub Manager** in Applications. This Swift AppKit application needs Git for local work and the GitHub CLI for online views. For an existing account run `gh auth login` in Terminal. The manager uses that sign-in.

* Choose **Open Folder** for a trusted local repository. Recent folders stay in your account. **My repositories** opens at launch. **Sync all** retrieves all pages from the GitHub account, including collaborations and accessible organization projects. It refreshes metadata only. Filter by visibility or search the list.
* Select **Manage** to open online, clone with Git history or save a default-branch ZIP to `~/Downloads`. Downloads keep existing files and have a 1 GiB limit. ZIP and administrative actions share the host service in Nautica Native 0.5.0-105.1 or later. Without it you can still list, clone and open projects online.
* **Make Public**, **Make Private** and **Delete** require administrator access, an exact owner/name and an explicit confirmation click. Check history and Actions logs before making a project public. Public copies can survive a later visibility change. GitHub may restrict these actions. If deletion needs additional permission, use **GitHub settings** to review it on the web. Local folders stay in place. Sync again before retrying an uncertain change.
* Select a path to inspect changes. Stage files individually. **Commit** includes every staged change, including changes previously staged outside the app. Review the confirmation first. Git hooks and filters run under your account.
* **History** opens commit patches. **Branches** switches only with a clean tree. Pull requires a clean tree and a fast-forward. Push confirms the current branch and destination on origin.
* Select any pull request, issue or Actions run to review it on GitHub. These views and history show up to 100 results. Filter by title, branch or status.
* **AI helper** has a setup guide. Choose and test a provider for this session before asking a question. The optional Native bridge receives the question you approve. The app never attaches your repository automatically.

## Build and test

Version 1.2.0 build 4 uses [PacificWindowApplication](../sdk/PacificApp/Sources/PacificApp/Application.swift) for one AppKit window. Use the Actions menu or Command+1 through Command+8 to choose a section. Command+O opens a folder. Command+R refreshes the section. Those ten commands are unavailable while Git runs or repository settings are open. The search and commit fields have separate accessible names. Some drawn rows and repository management controls still require a pointer.

Follow Testing Swift controls in the full desktop sources from the Desktop checkout. The current source requires the new AppKit methods. After testing, run `pacific install "$out/GitHub Manager.app"` to install the bundle. Pass `--folder /path/to/project` to the executable for a specific workspace.
