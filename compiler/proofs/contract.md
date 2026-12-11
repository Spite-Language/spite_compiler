# proofs

The facts proved over the built high representation, before any optimisation.

- `proofs.spite`: the entry, `Proofs.Proofs`; `build_plan/proof_list.spite` registers each proof the build's plan runs, in order, and its `run` runs them. It declares the `LowProof` kind too.
- `<proof>/proof.spite`: one proof, class `Proof`, with the helpers only it needs beside it; what several proofs read lives with the representation.
  No proof tests the build's mode: a plan that does not run one leaves it out of its list, and the one setting a
  proof is given when made is `fixpoint_loops`' `may_build_worklists` (`build_plan/contract.md`).

A proof that decides whether code is accepted hands what breaks it to a rule of `validators`; one that only makes code cheaper records its facts for a pass. `../PROOFS.md` lists them.
