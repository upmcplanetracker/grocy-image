# grocy-image

An unofficial container image for [Grocy](https://github.com/grocy/grocy), built from its official release, for Docker and Podman. Thanks to Bernd Bestel for Grocy.

> **AI warning:** I used Claude heavily to make this. Read it before you run it.

- Checks for a new Grocy release and Debian security fixes every Monday and Thursday, so it can run a few days behind Grocy.
- Only published if a login test passes and [Trivy](https://github.com/aquasecurity/trivy) finds no high or critical vulnerability that has a fix.
- For amd64 and arm64, Debian based, runs without root.
- Copies your database to `/config/data/backups` every week, and before a new Grocy version touches it.

## Docker

Save [`compose.yaml`](compose.yaml) in a new folder, set your time zone in it, then run this in that folder:

```bash
docker compose up -d
```

To update: `docker compose pull && docker compose up -d`

## Podman

Copy [`grocy.container`](grocy.container) to `~/.config/containers/systemd/`, set your time zone in it, then:

```bash
systemctl --user daemon-reload
systemctl --user start grocy
```

To update: `podman auto-update`

## Then

Open `http://<server>:9283`, log in with `admin` / `admin` and **change the password**.

Coming from `linuxserver/grocy`? Follow [these steps](CONFIGURATION.md#coming-from-linuxservergrocy), your data carries over. Settings, HTTPS and everything else are in [CONFIGURATION.md](CONFIGURATION.md), changes to this image in [CHANGELOG.md](CHANGELOG.md).

## Hobby project

I'm a hobbyist. This is a personal build with no support. It isn't meant for sale, and I never intend to make money from it. No thanks needed: I'm not doing this for attention.
