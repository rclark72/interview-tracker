Made-up emails for the `bin/rails replay` specs, in the shape the sample fetcher writes to
`SAMPLES_DIR`. Rows of `labels.csv` are deliberately out of date order.

`replay-runs/` holds one saved full run with an answer recorded for every Email the prefilter
passes, so a full replay of this folder reuses them and makes no LLM call. It was recorded with a
scripted LLM; if the prompt, the preparation or these emails change, record it again (the digests
of the prepared texts no longer match, and the command spec's calls fail with no key).
