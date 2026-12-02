# kc-engineer:staff-rails-engineer detail

### One spec per behaviour

- A request spec for a new update rule had nineteen cases across two files, half of them repeating the same refusal with a different input. One shared example per refusal (`it_behaves_like 'a refused edit', :forbidden`) and one case per rule held the same behaviour in eight.

### Leave the spec file better

- The same file's older cases repeated the request five times and stubbed then expected the same call. A helper per request and a table of channels for the accept cases cut it while every behaviour stayed covered.
