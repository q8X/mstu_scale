# mstu group scale

An addon for mstu that scales an entire group like a single object, keeping its shape and position.

## Why

mstu can scale a group, but only per object.
Every element scale on its own spot, so elements run into each other.
This addon scales the group as a whole, like one big object.

| Before | mstu scale (x2) | This addon (x2) |
|---|---|---|
| ![before](images/before.jpg) | ![mstu](images/mstu.jpg) | ![addon](images/addon.jpg) |

## Install

1. Download `mstu_scale.zip` from the [releases page](../../releases).
2. Put it in your server's resources folder.
3. Start mstu, then start mstu_scale.
4. The first time only, type `aclrequest allow mstu_scale all` in the server console. mstu_scale then sets up mstu and restarts it for you.

mstu's own files are never changed. The addon only adds one small file to it.

## Use

- Create an mstu group.
- Hold **Num +** to scale up, or **Num -** to scale down.
- Hold **L Shift** too for fast scaling, or **L Alt** for slow scaling.
- mstu's undo and redo buttons work on scaling too.

## Keys

- It uses the editor's own scale keys.
- Change them in MTA Settings -> Binds -> editor_main.

![binds](images/binds.png)

- Older editors don't have scale keys. There, type `/mstuscale` to pick your own.

![panel](images/panel.png)

## Settings

- `mstuResources`: the mstu resources to use. Default `mstu,mstu16`.

## License

Do whatever you want with this addon. See [LICENSE](LICENSE).

## Credits

This addon was built with the help of Claude.

Have fun mapping!
