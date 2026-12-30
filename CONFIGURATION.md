# Configuration

- [Settings](#settings)
- [Where the data is](#where-the-data-is)
- [File ownership](#file-ownership)
- [Database copies](#database-copies)
- [Updates](#updates)
- [Security](#security)
- [Coming from linuxserver/grocy](#coming-from-linuxservergrocy)
- [Maintaining this repo](#maintaining-this-repo)

## Settings

Every `Setting(...)` in [Grocy's config file](https://github.com/grocy/grocy/blob/release/config-dist.php) also works as an environment variable with `GROCY_` in front:

| Setting | `compose.yaml`, under `environment:` | `grocy.container` |
|---|---|---|
| Currency | `GROCY_CURRENCY: EUR` | `Environment=GROCY_CURRENCY=EUR` |
| Time zone | `TZ: Europe/Berlin` | `Environment=TZ=Europe/Berlin` |

You can also edit `/config/data/config.php`. If a setting is in both places, the environment variable wins. The `DefaultUserSetting(...)` lines, what new users start with, only work in that file.

For your own PHP settings, mount a file as `/usr/local/etc/php/conf.d/zz-own.ini`. Uploads are limited to 64 MB.

## Where the data is

Everything is in `/config/data`: the database (`grocy.db`), `config.php`, uploaded files (`storage`), your plugins, and the database copies (`backups`).

- **Docker:** in a volume named `grocy`.
- **Podman:** in `~/containers/grocy`.

### Use a folder for the data

With Docker, replace the volume with a folder and say who owns it. Run `id` to see your own numbers.

```yaml
    user: "1000:1000"
    volumes:
      - ./config:/config
```

Remove the `volumes:` block at the end of the file, and create the folder before the first start with `mkdir config`. Otherwise Docker creates it as root.

## File ownership

If the log says `Can't write to /config/data`, the files belong to a different user than the one the container runs as.

- **Docker with a folder:** set `user:` to the owner of the files, or change the owner with `sudo chown -R 1000:1000 ./config`. Without `user:`, the container runs as `33:33`. Any user works except root.
- **Docker without root:** leave `user:` out, and let the container change the owner: `docker run --rm -u 0 --entrypoint chown -v /path/to/folder:/config ghcr.io/upmcplanetracker/grocy -R 33:33 /config`
- **Podman without root, using `grocy.container`:** `podman unshare chown -R 0:0 ~/containers/grocy`. Inside `podman unshare`, `0:0` means you.

## Database copies

In `/config/data/backups`:

| File | When | How many |
|---|---|---|
| `grocy-weekly-2026-12-30.db` | Every 7 days, checked at the start and every hour | The newest 8 |
| `grocy-before-4.8.1.db` | Before a new Grocy version touches the database | All of them |

`BACKUP_KEEP` changes the 8. `0` makes no weekly copies, and leaves the old ones where they are.

The copies are made by SQLite itself, so they are complete even while Grocy is in use. If the database turns out to be damaged, the log says so and the older copies stay.

**This doesn't replace a backup:** the copies are on the same disk, and pictures and other uploads (`storage`) are not in them. Back up the whole folder somewhere else too.

To use one: stop the container, replace `grocy.db` with the copy, delete `grocy.db-journal` if there is one, and start it again.

## Updates

New images are built every Monday and Thursday, around 07:17 UTC, from the newest Grocy release and the current Debian packages. A new Grocy version can therefore take a few days to show up here. It takes longer if the login test or the vulnerability scan fails, because then nothing is published and `latest` stays on the last good build.

Vulnerabilities that Debian hasn't fixed yet don't stop a build, but they are listed in its log.

| Tag | What you get |
|---|---|
| `latest` | The newest build |
| `4.8.1` | The newest build of that Grocy version |
| `4.8.1-20261228` | Exactly that build |

Podman can update by itself: `systemctl --user enable --now podman-auto-update.timer`

Grocy upgrades its database by itself, and that can't be undone. To go back to an older version, stop the container, replace `grocy.db` with the copy from `backups`, and use the older version's tag.

## Security

How the container is locked down:

- It doesn't run as root, has no Linux capabilities, and can only write to `/config` and `/tmp`.
- The image has no compilers and no setuid files, and PHP can't start other programs. A plugin that needs to won't work.
- Uploaded files can't run scripts in your browser.
- API keys in web addresses stay out of the log.
- Other websites can't show Grocy in a frame, and neither can dashboards on another address.

What is up to you:

- Change the `admin` password right after the first login.
- Use HTTPS if you can reach Grocy from the internet. Put a reverse proxy such as Caddy in front, and let it send the `X-Forwarded-Proto` header (Caddy does by itself). The login cookie is then only sent over HTTPS.
- Docker opens published ports past `ufw`. If only a proxy on the same server needs Grocy, publish `127.0.0.1:9283:8080`.
- If you use `ReverseProxyAuthMiddleware`, make sure that only the proxy can reach the container. Grocy believes the user name in the header, no matter who sends it.

## Coming from linuxserver/grocy

Both images keep everything in `/config`, so your products, users, pictures and plugins carry over. This is what changes:

| | linuxserver/grocy | This image |
|---|---|---|
| Image | `lscr.io/linuxserver/grocy` | `ghcr.io/upmcplanetracker/grocy` |
| Port in the container | `80` | `8080` |
| HTTPS | Port `443` | None, use a reverse proxy |
| File owner | `PUID` and `PGID` | `user:` in Docker, `UserNS=` in Podman |
| `TZ` and `GROCY_...` variables | Yes | Yes, the same |

### 1. Stop the old container and back up its folder

Use the folder that you have mounted as `/config`:

```bash
docker stop grocy
sudo cp -a /path/to/grocy /path/to/grocy-backup
```

Don't skip this. The first start can upgrade the database, and the old image may not be able to read it after that.

### 2. Check `AUTH_CLASS`

Grocy 4.7 renamed its login classes. If your `config.php` is from before that, Grocy only shows `Configured AUTH_CLASS ... does not exist`.

Open `data/config.php` in your folder. If the `AUTH_CLASS` line doesn't have `\Auth\` in it, add it:

```diff
-Setting('AUTH_CLASS', 'Grocy\Middleware\DefaultAuthMiddleware');
+Setting('AUTH_CLASS', 'Grocy\Middleware\Auth\DefaultAuthMiddleware');
```

`LdapAuthMiddleware` and `ReverseProxyAuthMiddleware` need the same change. If you set `GROCY_AUTH_CLASS` as an environment variable, change it there.

### 3. Switch the image

**Docker Compose.** Use [`compose.yaml`](compose.yaml) from this repo, with your old folder and your old `PUID` and `PGID`:

```yaml
    user: "1000:1000" # your PUID:PGID
    volumes:
      - /path/to/grocy:/config
```

If your `PUID` was `0`, pick a normal user and make it the owner of the folder, because this image doesn't run as root. Remove the `volumes:` block at the end of the file, and add any `GROCY_...` variables you had. Then remove the old container with `docker rm grocy` and run `docker compose up -d`.

**Docker without Compose**, for example on a NAS. These are the same settings as one command:

```bash
docker rm grocy
docker run -d --name grocy --restart unless-stopped \
  --user 1000:1000 -p 9283:8080 -e TZ=America/New_York \
  -v /path/to/grocy:/config \
  --read-only --tmpfs /tmp --cap-drop ALL --security-opt no-new-privileges:true \
  ghcr.io/upmcplanetracker/grocy:latest
```

**Podman without root.** Use [`grocy.container`](grocy.container) with your old folder in both places where it says `%h/containers/grocy`. Then make the files yours, because the old image stored them under another user:

```bash
podman unshare chown -R 0:0 /path/to/grocy
```

**Podman as root.** Use `grocy.container`, but replace the `UserNS=` line with `User=1000` and `Group=1000` (your `PUID` and `PGID`).

### 4. Check what else points to the old container

- **A reverse proxy in the same container network** has to use port `8080` now, for example `http://grocy:8080`. One that uses `http://<server>:9283` needs no change.
- **HTTPS on port 443 of the old container** is gone. Put a reverse proxy in front.
- **Your own health check** has to use port `8080`, or can go: this image has one.
- **Phone apps and Home Assistant** need no change if the address stays the same. API keys keep working.

### 5. Start it and log in

Log in with your usual user, not `admin` / `admin`. The log should say `Saved a copy of the database` and `Starting Grocy`. If you see an empty Grocy instead, the wrong folder is mounted: the one you want has `data/grocy.db` in it.

### What doesn't carry over

- Changes you made to the old web server or PHP, in `nginx` and `php`. For PHP, see [Settings](#settings).
- linuxserver extras: `DOCKER_MODS`, `UMASK`, `FILE__` variables and custom scripts.

Once everything works, you can delete the folders that only the old image used: `keys`, `log`, `nginx`, `php` and `www`. Keep `data`.

### Going back

Stop the new container, put your backup folder back, and start the old image.

## Maintaining this repo

- **Dependabot** opens pull requests for PHP (Mondays and Thursdays) and for the GitHub Actions (weekly). Merge the PHP ones soon: PHP's own security fixes only get into the image that way, and Trivy can't see when they are missing. Debian packages and Grocy need no pull request, every build picks up the newest.
- **If a build on `main` fails**, scheduled or not, a workflow opens the issue "The image is no longer being updated", assigned to you, so GitHub mails it. More failures are added to it, and the next build that works closes it.
- **The version** of this repo is in `VERSION`: raise it with every change to the image or the docs, add it to [CHANGELOG.md](CHANGELOG.md), and make a release `v` plus that number after merging. The log and the image label `io.github.upmcplanetracker.grocy-image.version` show it. The tags of the image are Grocy's versions.
- **If the vulnerability scan fails**, the build log says which package it is. For a Debian package, run the build again later. For something that Grocy ships, it takes a new Grocy release.
- **GitHub turns off the schedule** of a public repo after 60 days without a commit. Merging Dependabot's pull requests prevents that.
