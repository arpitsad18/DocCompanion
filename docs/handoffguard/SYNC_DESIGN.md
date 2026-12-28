# Sharing between phones: a design for later

**Not built.** Today both doctors use one phone. This describes what a hospital
would need to approve before anything leaves it.

## What must be true first

- The hospital owns the service, the keys and the decision to switch it on.
- Patient lists come from the hospital's own system, not from what people type.
- There is a signed data protection assessment and a clinical safety case.
- Personal phones are enrolled in, or excluded by, the hospital's device policy.

## Shape

```
giver's phone ── sealed handover ──> hospital relay ──> receiver's phone
      ^                              (can't read it)            │
      └────────────── signed receipt, per patient <─────────────┘
```

1. **Identity.** Hospital single sign-on. Each phone makes a key pair in its
   secure hardware and the hospital signs the public key.
2. **Sealing.** Each handover is encrypted to the named receiver's phones and
   signed by the giver. The relay sees who, when and how big, not what.
3. **Accepting.** The receiver's app checks the signature, shows the handover and
   sends back a signed receipt for each patient, tied to a hash of exactly what
   was shown.
4. **Ownership.** Jobs belong to the giver until the receipt arrives. Sent,
   delivered, opened and accepted are separate, and shown separately. No receipt
   in time is flagged to the giver; it never counts as accepted.
5. **Corrections.** A change after sending makes a new version. Acceptance of an
   old version is shown as such.
6. **Keeping.** The relay deletes on receipt or after a short limit. The record of
   who accepted what goes to the hospital's audit log.

## What the app already has for this

Handovers, items, owners, acknowledgements and acceptance are separate records
with stable ids and times. `acceptItem` in `lib/features/work/receive_page.dart`
is one transaction, and is where a receipt would be produced.

## Questions for the hospital

What happens to jobs if nobody accepts? Who may take a patient back? How is a lost
phone cut off? How long is the audit kept? Which patient identifier is trusted?

## Not to be done in the meantime

No export to messaging apps, no shared cloud folder, no "temporary" server.
