# Epic Online Services (EOS) setup — free keys, 10 minutes

FacilityBound can host internet games through Epic Online Services: the host gets a 6-letter
invite code, the friend types it, and EOS connects the two PCs directly (NAT punch-through) or,
if that fails, through Epic's free relay. No port forwarding. "Direct IP / LAN (ENet)" stays as
the backup option in the Host / Join dialog.

EOS is free. Players don't need Epic accounts (the game logs in with an anonymous device id).

## 1. Get the keys (once, by the developer)
1. Go to https://dev.epicgames.com/portal and sign in with an Epic Games account
   (create one if needed). Accept the developer agreement and create an **Organization**
   (any name).
2. Click **Create Product**, name it `FacilityBound`.
3. Open the product → **Product Settings**. Under **SDK Download & Credentials** /
   **General** copy:
   - **Product ID**
   - **Sandbox ID** — use the *Dev* sandbox
   - **Deployment ID** — the deployment that belongs to that Dev sandbox
4. Still in Product Settings → **Clients** → **Add new client**:
   - Client name: `facilitybound-game`
   - Client policy: **Add new client policy** → type **Peer2Peer** (allows Connect login,
     Lobbies and P2P — everything the game uses). Save.
   - Copy the **Client ID** and **Client Secret**.
   You do NOT need Epic Account Services, brand review or a store page for this.

## 2. Paste them in
1. In the game folder (next to `project.godot`), copy `eos_keys.template.cfg` to
   **`eos_keys.cfg`**.
2. Replace each `PASTE_...` value with yours (keep the quotes). Save.
   `eos_keys.cfg` is gitignored, so it never ends up in git.
3. Restart the game/editor. In **HOST GAME** / **JOIN GAME** pick
   **Epic Online Services**; the orange "add your Epic keys" note is gone.
4. Your friend needs the same `eos_keys.cfg` in their copy of the game (send the file
   privately; the client secret identifies your product, not you).

## 3. Play
- Host: HOST GAME → Epic Online Services → Host. The room header shows the invite code
  (e.g. `K7QX2M`); "Copy invite code" copies it.
- Friend: JOIN GAME → Epic Online Services → type the code → Join.
- The room shows per player `Direct` or `Relayed` plus the ping.

## Notes
- Plugin: 3ddelano's **epic-online-services-godot** (EOSG) 2.3.1, MIT licence
  (`addons/epic-online-services-godot/LICENSE.md`), wrapping Epic's free EOS SDK 1.19.
  Only its GDExtension is used (no editor plugin / autoloads to enable).
- The plugin binaries live in `addons/epic-online-services-godot/bin/` and are not in git
  (Windows: `bin/windows/*.dll` + `bin/windows/x64/xaudio2_9redist.dll`). Get them from
  https://github.com/3ddelano/epic-online-services-godot/releases (v2.3.1, windows.zip).
- Keys can also go in `%APPDATA%/Godot/app_userdata/<project>/eos_keys.cfg` (checked first).
