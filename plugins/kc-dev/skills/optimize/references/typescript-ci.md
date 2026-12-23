# Example: a TypeScript test suite and its CI

A large React repo with thousands of tests. The goal was every CI job under a minute, with no more jobs and no more cost. The slowest job went from 217 s to 55 s.

## The slowest job after each step

| Step | Slowest job |
|---|---|
| Start | 217 s |
| A faster installer, test runner, linter and type checker | 98 s |
| Stylesheets read once, not once per test | 86 s |
| Cheaper drawing in the test setup | 75 s |
| Tests of the same screen merged | 72 s |
| No package cache, no unused downloads, more merging | 59 s |
| More tests merged | 55 s |

- One run per row, so a few seconds either way are the machine.

## The first answer was wrong

- The new test runner started 1.7 times slower than the old one, and the first advice was to stay on the old one.
- The profile showed why. Every test file loaded all of an icon library, over 10,000 files. The old runner's setup rewrote that import; the trial did not. With that fixed, the two were level.
- With test files sharing loaded code, the new one was 1.8 times faster. A newer version and a newer simulated browser made it 3.1 times.

## Where to look

1. **Per job:** check out, set up, install, load, run, clean up. Read the step times of several runs.
2. **Install:** time the cache as well. Unpacking a saved package folder took longer than downloading everything (11.6 s against 8.7 s).
3. **Loading:** run the suite with a name filter that matches no test. What is left is load time.
4. **Imports:** count the files one test loads. An index file that exports everything loads everything.
5. **Setup that runs per test:** styles, themes, translations, fake data. Do it once for the whole run when nothing changes it.
6. **Drawing:** count how often each screen is drawn. Most tests drew the same screen again to check one more thing.
7. **Real waits:** a poll interval, a debounce, a tooltip delay, a raised timeout. Search for them.
8. **Typing:** entering text a key at a time redraws the form at each key.
9. **Lint:** time each custom rule. Here the home-made rules took about 70% of the lint time.

## Tried and dropped

- Another simulated browser: the same speed within noise, and more failures.
- Splitting the suite over more jobs, or evening out the split: the tests stay as slow as before.
- Compiling ahead of time: compiling took longer than it saved.
- Remembering computed styles: 1 to 4 percent, for code that is hard to trust.

## Traps

- A laptop said the new installer was twice as fast. On Linux the lead was 1 to 3 seconds.
- A job that finished in 19 s had reused saved results. Look for what the task runner says about its cache.
- Times taken while other work runs on the machine cannot be compared.
- Test files that share a process affect each other. A mock, a global or an environment variable left behind fails a later file.

## Proof that no check was lost

- The number of checks stayed within 1 percent. That alone proves little.
- About 8,000 small bugs were put into the code, one at a time, and the old and the new tests ran against each. The new ones missed three that the old ones caught, all fixed since:
  - text was pasted where the behaviour happens at each key;
  - "the button is hidden" was checked before the page had updated;
  - the old test had caught the bug by luck, through an unrelated warning.

## How to compare old and new tests

1. Check out the same app code twice, once with the old tests and once with the new.
2. Put every bug in the code switched off, and switch one on by its number from an environment variable: a condition turned round, a call left out, a default removed, a label changed.
3. Run both sides with every bug off. When a test fails now, the tool broke something, not the tests.
4. Record which test file reaches which bug, and run only those.
5. A bug the old tests catch and the new ones miss is a lost check. Run it twice, then fix the test.
