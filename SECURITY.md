# Security Policy

## Reporting a vulnerability

Please use GitHub's [private vulnerability reporting][pvr] on this repository
rather than opening a public issue. That keeps the details out of the open until
there is something to upgrade to.

[pvr]: https://github.com/mineiro/gaffer/security/advisories/new

gaffer is a personal project maintained by one person. Expect an initial reply
within a week or so, and please assume good faith about the pace rather than
about the priority.

## What gaffer is

An unprivileged daemon running inside a desktop login session. It holds no
credentials, opens no listening TCP socket, and needs no elevated privileges.
It speaks mDNS on the local link and plain HTTP to lights on the LAN.

## Known and accepted properties

These are design consequences, not oversights. Reports about them are welcome as
discussion, but they will not be treated as vulnerabilities.

**Any process in your session can control the lights.** The local Unix-domain
socket (`0600` inside a user-owned runtime directory) and, on Linux, the D-Bus
session bus are the trust boundary. A process already running as you could talk
to the lights directly over the network anyway, so there is no privilege to
escalate.

**Discovery is unauthenticated.** mDNS has no notion of identity, so anything on
your local link can advertise `_elg._tcp.local` and cause `gafferd` to send
Elgato-shaped HTTP requests to an IPv4 address and port of its choosing. This is
inherent to zero-configuration discovery — mDNSResponder, Avahi, and every other
mDNS client share it — and an attacker in that position can already reach the
lights unaided. gaffer does not restrict discovered addresses to private ranges,
because doing so would break legitimate setups (a light reachable over a VPN,
for instance) for no real gain.

What is *not* accepted, and is enforced by unit tests, is anything beyond that:
the request must remain an Elgato-protocol request to the advertised endpoint.

- Endpoints store a **parsed IPv4 address and port**, never a hostname. mDNS
  does not validate characters in a received name, so formatting an SRV target
  into a URL could inject an arbitrary path or userinfo. A parsed `Ipv4Addr`
  cannot express a path, query, or userinfo.
- The HTTP client **does not follow redirects** and caps response bodies at
  1 MiB with a 5-second timeout. A hostile device cannot answer with `Location:`
  to redirect a `PUT` elsewhere.

**Device-supplied text is sanitised at the daemon.** Names, models, and firmware
strings are attacker-controlled and reach terminals, status bars, the desktop
UI, logs, and IPC/D-Bus clients. Control characters are stripped on entry via
`gaffer.core.text.sanitize`, preventing ANSI escape injection and NUL bytes.

**Device ids are canonicalised on entry.** Hardware MAC addresses are normalised
via `gaffer.core.text.normalize_id` (capped at 128 ASCII alphanumerics) so two
punctuations of the same MAC cannot collide or let a crafted announcement
unregister a genuine light.

**Light traffic is unencrypted.** The Elgato Key Light HTTP API offers no TLS
and no authentication. Anyone on the LAN can read and change light state
regardless of gaffer.

## What would be a vulnerability

- Anything letting a process *outside* your session control the lights or reach
  the daemon.
- Memory corruption or a crash reachable from network input (a crash in a
  session service is a denial of service).
- The daemon acting on discovered data in a way that goes beyond issuing
  Elgato-protocol requests to the advertised endpoint.
- Anything that leaks the D-Bus session address, release signing keys, or other
  credentials.

## Supported versions

The tip of `main` is what gets fixed. There are no maintained release branches.
