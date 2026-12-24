# tinycast-extensions

Native extensions for [Tinycast](https://github.com/abue-ammar/tinycast), written in Swift.

| Extension | Commands |
| --- | --- |
| [Set Audio Device](extensions/set-audio-device) | Set Output Device, Set Input Device |

Release builds of Tinycast can't run native extensions yet. Until they can, these need **Tinycast
Dev**, a debug build of Tinycast. It keeps its own settings, so it can sit beside the normal app.

## Requirements

An Apple silicon Mac with macOS 26 or later and Xcode 27.

## Build Tinycast Dev

`TINYCAST_COMMIT` names the Tinycast commit these extensions are built against.

```sh
git clone https://github.com/abue-ammar/tinycast.git .upstream/tinycast
git -C .upstream/tinycast checkout "$(cat TINYCAST_COMMIT)"
```

Create the signing identity in Tinycast's `docs/signing.md`, section 1, then build the app as its
`docs/development.md` describes. In Tinycast Dev, open **Settings › Extensions** and turn on
**Enable Extensions** and **Run bundles from the developer folder**.

## Build an extension

```sh
swift test
./scripts/pack.sh set-audio-device --link
```

`--link` puts the bundle in Tinycast Dev's developer folder. Run the script again after a change.

## Layout

- `extensions/<id>/`: one extension, with its manifest, sources, tests and assets.
- `Sources/ExtensionKit/`: the client that talks to Tinycast. It stands in for the official SDK,
  which isn't public yet.
- `Sources/TinycastProtocol/`: message types copied from Tinycast. Don't edit them. To update, change
  `TINYCAST_COMMIT` and run `./scripts/sync-protocol.sh <Tinycast checkout>`.

## License

AGPL-3.0, the license of the Tinycast code in `Sources/TinycastProtocol`.
