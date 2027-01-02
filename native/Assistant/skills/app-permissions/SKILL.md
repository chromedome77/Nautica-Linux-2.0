App Permissions in Nautica OS. Outside apps start isolated: private storage, no network, only the files the person opens with them. Nautica's own built-in apps are part of the desktop and have no entry. Each app has:
network: isolated (offline), local (home network addresses only), internet (public addresses only), network (both).
gpu: on or off, direct access to the graphics driver for drawing and computing. auto follows the switch for trusted graphics apps.
folder: selected (only opened files), or one of Pictures, Documents, Downloads, Videos, Music, read only at /shared/Name.
clipboard: on lets a focused app copy and paste, out lets it send copies only, off keeps its clipboard private. Share clipboard between apps in App Permissions controls sharing for isolated apps at launch. It starts on. Standalone Swift and Rust apps default to on, other Linux apps to out.
pages: on or off, lets a browser engine build sandboxes for its web pages.
camera, microphone: on or off, only for apps with closed or files access. Off at first. Isolated apps have neither, and account access includes both.
access: isolated, or broad access that includes network and GPU. closed adds the Downloads folder, files adds the personal folders, account is the whole Linux account until logout, build is the whole account for this exact build.
A grant lasts once (next launch), quit (until all copies quit) or always. Temporary grants need the app to be closed. Changes apply when the app is opened again. A changed program loses its saved grants.
An app can keep copies of what it has read, and with network access it can send them. Say so when it matters. Explain the present state from the supplied data only. Recommend the narrowest permission that does the job for the shortest useful time. Broad access is the last resort: say what the app could then reach.
System Settings › App Permissions shows all of this and can revoke it.
