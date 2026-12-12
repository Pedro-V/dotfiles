# Network

## DEBOASTAY 5 GHz stalls (December 2026)

Heroes of the Storm felt sluggish about every 30 s while FPS and the in-game ping stayed steady. Measured on
2026-12-12, pinging the router (192.168.0.1) every 200 ms:

| Link | Pings over 80 ms | Pattern |
|---|---|---|
| DEBOASTAY5G (router, 5 GHz, ch 149) | 15–21 per 45 s, up to 530 ms | every 5.0 s |
| DEBOASTAY2G (same router, 2.4 GHz, ch 11) | 0 of 274 (max 67 ms) | none |
| Galaxy A36 hotspot (5 GHz, ch 149) | 0 of 209 (median 3 ms) | none |

Pings to 1.1.1.1 spiked at the same times, so the stalls are on the link, not ICMP deprioritized by the router.

Ruled out by turning each off and re-measuring on DEBOASTAY5G: laptop CPU load and traffic (1–14 KB/s, no burst
at spike times), Windows Wi-Fi scans (2 scan events in 90 s; same stalls with `netsh wlan set autoconfig
enabled=no`), Location service, the MT7921 Bluetooth radio, adapter Power Saving and Roaming Aggressiveness,
PCIe ASPM and the power plan's wireless power mode, and FortiClient.

Conclusion: the router's 5 GHz radio stalls; the laptop (MediaTek MT7921, driver 3.5.0.1349) is fine.
*Inference*: the ~30 s sluggishness in game is the largest of the 5 s stalls (over 300 ms); not measured in game.

The router is Claro's (web UI at http://192.168.0.1, login on its label). Only ports 80 and 443 answer; no SSH,
Telnet or TR-069 from the LAN, and Claro pushes its firmware.

### Method

The tests above are reusable for any periodic-latency complaint:

- Ping the gateway every 200 ms with `System.Net.NetworkInformation.Ping` (not `Test-Connection` once a second,
  which misses the rhythm) and log only samples over 80 ms with their timestamp; a fixed period stands out.
- Register for WLAN notifications (`WlanRegisterNotification`, source `0xFFFF`) in the same run to see whether
  OS scans or roaming line up with the spikes.
- A/B against a second network (phone hotspot) separates the laptop from the router.
- Run `powercfg` from PowerShell: Git Bash rewrites `/setacvalueindex` as a path.
