# grocy-image

An unofficial container image for [Grocy](https://github.com/grocy/grocy), built from its official release. Thanks to Bernd Bestel for Grocy.

> **AI warning:** I used Claude heavily to make this. Read it before you run it.

- Rebuilt every Monday with the newest Grocy release and Debian security fixes. Nothing is published unless the login test passes.
- Debian based, runs without root, amd64 only.
- Copies your database to `/config/data/backups` before a new Grocy version touches it.

## Run it

Copy [`grocy.container`](grocy.container) to `~/.config/containers/systemd/`, then:

```bash
systemctl --user daemon-reload
systemctl --user start grocy
```

Open `http://<server>:9283`, log in with `admin` / `admin` and change the password.

Tags: `latest`, a Grocy version like `4.8.1`, or one exact build like `4.8.1-20261228`.

Any Grocy setting works as an environment variable with `GROCY_` in front, for example `GROCY_CURRENCY=USD`. You can also edit `/config/data/config.php`.

## Coming from linuxserver/grocy

It uses the same `/config` folder. Back that folder up first, then change three things: the image name, the container port (`8080`, not `80`), and the user (`UserNS=` as in `grocy.container` instead of `PUID` and `PGID`).

If it says it can't write to `/config/data`, the files belong to another user. Fix that with `podman unshare chown -R 0:0 <your config folder>`.

## Hobby project

I'm a hobbyist. This is a personal build with no support. It isn't meant for sale, and I never intend to make money from it. No thanks needed: I'm not doing this for attention.
