# Changelog

Changes to this image, newest first. For Grocy itself, see [its own changelog](https://grocy.info/changelog).

## 1.0.1

- `BACKUP_KEEP=08` or `09` never deleted an old weekly copy, and `010` kept 8 instead of 10: the shell takes a leading zero for an octal number. Now the log says that the number can't be used, and 8 copies are kept.

## 1.0.0

The first version with a number. Nothing to change in your Compose file or Quadlet.

- A copy of the database every week, the newest 8 are kept. `BACKUP_KEEP` changes that. [Details](CONFIGURATION.md#database-copies)
- If a build fails, an issue in this repo says so. Before, `latest` just stopped getting updates.
- The log shows the version of the image next to Grocy's.
