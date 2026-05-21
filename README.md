# torexpose

Expose a local web server as a Tor hidden service with a single command.

## Usage

```bash
sudo ./torexpose.sh <local-port> [options]
```

**Expose a local web server:**

```bash
sudo ./torexpose.sh 8080
```

**Check status and .onion address:**

```bash
sudo ./torexpose.sh --status
```

**Remove the hidden service:**

```bash
sudo ./torexpose.sh --stop
```

## Options

| Option | Description |
|---|---|
| `--dir <path>` | Hidden service data directory (default: `/var/lib/tor/torexpose`) |
| `--stop` | Remove the hidden service configuration |
| `--status` | Show current hidden service status and .onion address |

## Requirements

- Root access (sudo)
- Debian/Ubuntu, RHEL/CentOS/Fedora, or Alpine Linux
- Tor (auto-installed if missing)

## License

MIT
