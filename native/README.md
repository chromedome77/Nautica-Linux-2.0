# Native Terminal

This directory carries the [Swift app](Swift/Apps/Terminal/Terminal.swift), tab and profile support, [Hydra controls](Swift/Apps/Terminal/Nodes.swift), the PTY bridge and Terminal services from [Native 226.1](https://github.com/chromedome77/Nautica-Linux-2.0/tree/b5f0cb009ebe2101256a0d6d8570a683a8d0378c/native). The compositor, shared Swift UI and application policy remain part of that desktop. The older desktop branches remain usable.

## Build with the matching host

Run from the root of a Git clone containing the Native branch. Use a new disposable worktree. The integration step modifies the specified Native checkout.

```sh
git fetch origin native-0.4
git worktree add --detach ../terminal-host b5f0cb009ebe2101256a0d6d8570a683a8d0378c
python3 -IB native/integrate.py ../terminal-host/native
cd ../terminal-host/native
python3 -B -m unittest discover -s tests -p 'test_terminal*.py'
```

Follow the [Native build instructions](https://github.com/chromedome77/Nautica-Linux-2.0/blob/b5f0cb009ebe2101256a0d6d8570a683a8d0378c/docs/Native-install.md) in the modified worktree. For the isolated root image, also run the [system staging step](../boot/README.md) before creating the manifest.

## Launching Firefox

A Native Terminal deliberately has no desktop display variables. With the updated image and session, use `firefox` without arguments. The utility requests the system Firefox launcher through the desktop's Applications controller. The browser keeps the desktop's existing permission policy. The request cannot specify a command, URL, environment, or application. A conventional graphical shell continues to use the system Firefox executable. Install Firefox with its standard desktop launcher on the host.

Terminal searches the Nautica system utilities and then the account's executable directories, including `/nautica/Users/<user>/.local/bin`. The host service keeps its own search path for background tasks.
