# 0g-pc-records

Public records for 0G Private Computer: the evidence behind every TLS certificate
the gateway (`router-api.0g.ai`) has used. The tools that write and check these
records are in [0g-pc-trust](https://github.com/0gfoundation/0g-pc-trust)
(`monitor/`); anyone can run them and keep an independent copy.

## What is here

| Where | What | Written by |
| --- | --- | --- |
| branch `evidence`, `evidence/<platform>/<domain>/<cert_sha256>/` | one gateway evidence bundle per certificate | the [archive workflow](.github/workflows/archive.yml), automatically |
| `main`, [`ct/known.json`](ct/known.json) | certificates for the domain that legitimately did not come from a gateway CVM, each with a public label | people, through reviewed pull requests |
| `main`, [`.github/workflows/archive.yml`](.github/workflows/archive.yml) | the job that archives bundles and checks Certificate Transparency every 15 minutes | people, through reviewed pull requests |

Each bundle directory holds:

```
bundle/      every file of the evidence bundle, byte for byte as the CVM served it
             (sha256sum.txt, quote.json, acme-account.json, cert-<domain>.pem)
meta.json    when and where it was first seen, and a summary
```

`<cert_sha256>` is the SHA-256 of the leaf certificate in DER form, the value
Certificate Transparency tools show for a certificate. A directory is written once
and never changed. `meta.json` is a convenience: checks recompute everything from
`bundle/`.

## Why it exists

A gateway CVM obtains its certificate inside the TEE and publishes an evidence
bundle that binds the certificate to a TDX quote. The bundle disappears when the
CVM does. Archiving it is what lets anyone check, later, that a certificate for the
domain was obtained by an attested gateway and not by someone else.

## What the records do not need you to trust

- **The bundles authenticate themselves.** Every file is bound by `sha256sum.txt`,
  and its digest is in the quote's `report_data`. A bundle cannot be made up
  without a TDX quote over it. Every run re-verifies every stored bundle and fails
  if one no longer verifies.
- **Certificate Transparency is the reference, not this repository.** Every
  publicly trusted certificate is logged, so the check runs the other way: it
  lists every certificate CT knows for the domain and requires each one to be
  archived, explained in `ct/known.json`, or older than archiving. A certificate
  missing from here is reported, not hidden.
- **Deleting records only produces alerts.** Removing a bundle turns its
  certificate into an unexplained one.

Not checked here: the quote's signature and measurements, and whether they match
a published release. Those checks belong to `pcverify cert` and the verification
SDKs in 0g-pc-trust.

## Checking the records yourself

```sh
go install github.com/0gfoundation/0g-pc-trust/monitor/cmd/pctrust-monitor@<commit>
git clone https://github.com/0gfoundation/0g-pc-records && cd 0g-pc-records
git worktree add store origin/evidence
pctrust-monitor ctcheck -domain router-api.0g.ai -archive store \
    -known ct/known.json -since 2026-12-07
```
