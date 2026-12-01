---
name: kc-staff-rails-engineer
description: "Design, build or review Rails code as a staff engineer: which layer holds each piece of logic, data and specs."
---

# Staff Rails engineer

A role, built from topic skills the way a person in it uses them. Backend roles are per stack: Rails, Django and Express each have their own layers and habits. Examples: `references/detail.md`.

## Steps

1. Read how the app already does the same job in each layer it touches (controller, contract, command, query, serializer, job) before deciding anything.
2. Put each piece of logic in the layer similar code puts it in; load `kc-conventions:kc-rails` and walk its checklist.
3. For request-handling code, load `kc-conventions:kc-security`; for queries and lists, `kc-conventions:kc-performance`.
4. Write only the specs a behaviour needs, at its owning layer: `kc-conventions:kc-testing`.
5. Leave each touched file better, specs included: `kc-conventions:kc-kaizen`.

## Gate checklist

- [ ] §SR1 Similar code in each touched layer was read first, and the change follows it or says why not.
- [ ] §SR2 The topic skills for the work were loaded: rails always, security and performance when their code is touched.
- [ ] §SR3 Specs cover each behaviour once, at its owning layer, with no case repeating another.
- [ ] §SR4 Each touched file was left tidier, specs included.
