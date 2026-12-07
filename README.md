# 0g-pc-records

Public records for 0G Private Computer: the evidence behind every TLS certificate
the gateway (`router-api.0g.ai`) has used. The tools that write and check these
records are in [0g-pc-trust](https://github.com/0gfoundation/0g-pc-trust)
(`monitor/`); anyone can run them and keep an independent copy.

## What is here

| Where | What | Written by |
| --- | --- | --- |
| branch `evidence`, `evidence/<platform>/<domain>/<cert_sha256>/<quote_sha256>/` | one gateway evidence bundle per certificate | the archive workflows, automatically |
| `main`, `ct/<domain>.json` ([mainnet](ct/router-api.0g.ai.json), [staging](ct/router-api-staging.0g.ai.json)) | certificates for the domain that legitimately did not come from a gateway CVM, each with a public label, including those issued before archiving began | people, through reviewed pull requests |
| `main`, [`.github/workflows/`](.github/workflows/) | the jobs that archive bundles and check Certificate Transparency every 15 minutes, one per environment | people, through reviewed pull requests |

Two environments are tracked, each by its own workflow so that each goes red on
its own:

| Workflow | Domain | What it is |
| --- | --- | --- |
| [`mainnet`](.github/workflows/mainnet.yml) | `router-api.0g.ai` | the public commitment; a red run is an alert |
| [`staging`](.github/workflows/staging.yml) | `router-api-staging.0g.ai` | a rehearsal lane, not a commitment: deploy and monitor changes that break the evidence chain show up here first |

Each bundle directory holds:

```
bundle/      every file of the evidence bundle, byte for byte as the CVM served it
             (sha256sum.txt, quote.json, acme-account.json, cert-<domain>.pem)
meta.json    when and where it was first seen, and a summary
```

`<cert_sha256>` is the SHA-256 of the leaf certificate in DER form, the value
Certificate Transparency tools show for a certificate; `<quote_sha256>` is the
SHA-256 of `quote.json`. A certificate can have more than one bundle, and the run
that stores a second one fails so that someone looks at it. A directory is written
once and never changed. `meta.json` is a convenience: checks recompute everything
from `bundle/`.

## Why it exists

A gateway CVM obtains its certificate inside the TEE and publishes an evidence
bundle that binds the certificate to a TDX quote. The bundle disappears when the
CVM does. Archiving it is what lets anyone check, later, that a certificate for the
domain was obtained by an attested gateway and not by someone else.

## What a green run means today

**Every certificate for the domain is accounted for, and nothing more.** The
check lists every certificate Certificate Transparency knows for the domain and
requires each one to have a bundle on file, to be listed in `ct/<domain>.json`, or
to be a wildcard certificate (a [documented gap](https://github.com/0gfoundation/0g-pc-trust/blob/main/docs/trust-model.md#known-gaps)).
A certificate that is none of these fails the run.

**A bundle on file does not yet show that a certificate came from a CVM.** The
checks here confirm that a bundle is internally consistent: its files match
`sha256sum.txt`, the quote's `report_data` field carries that file's digest, and
the certificate names the domain. They do not verify the quote's signature or its
measurements, so anyone can make a bundle that passes for any certificate. Whoever
can write to the `evidence` branch, control the zone the side records are
published in (`integratenetwork.work`), or intercept the archiver's connections
to the platform can therefore file one for a certificate of their own and keep it
from being reported. Holding a certificate for `router-api.0g.ai` and controlling
where that name points is not enough: bundles are fetched only from each side's
platform address, never from the domain. Closing this takes verifying each quote (its
DCAP signature, then its measurements and compose hash against the published
releases), which is what `pcverify cert` in 0g-pc-trust is for.

What holds regardless:

- **Certificate Transparency is the reference, not this repository.** Deleting a
  bundle turns its certificate into an unexplained one; changing one makes every
  later run fail.
- **A forged bundle cannot hide the genuine one.** Every distinct bundle is kept,
  so the real quote is archived next to any forgery, ready for verification.
- **Nothing is excused by date.** Certificates that predate the archive are listed
  in `ct/<domain>.json` by hash, frozen once and reviewed, not by the `not_before`
  date their CA chose.

## Checking the records yourself

```sh
go install github.com/0gfoundation/0g-pc-trust/monitor/cmd/pctrust-monitor@<commit>
git clone https://github.com/0gfoundation/0g-pc-records && cd 0g-pc-records
git worktree add store origin/evidence
pctrust-monitor ctcheck -domain router-api.0g.ai -archive store -known ct/router-api.0g.ai.json
```
