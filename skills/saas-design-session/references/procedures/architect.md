<!-- SaaSAllTheThings · framework-owned: replaced on upgrade. -->
# Architecture session

Settle a choice the reference architecture leaves open, or handle a request to deviate from it, and record the result as an ADR. The reference (`.satt/reference/`) has authority: it holds unless the human accepts an ADR that says otherwise. You propose; the human decides; the ADR is the only record.

Comes from: a build reporting `blocked: architecture`, a review finding, a "Decide:" item, onboarding (the stack), or the human asking ("can we use SQL?", "which UI tech for Windows?").

## Prepare
1. Read the reference topic and heading in question, and every ADR whose title is related (`grep -n "^# ADR" adr/*.md`). Don't re-propose something an ADR rejected without saying what has changed since.
2. Read any requirements documents that bear on this decision:
   - **Product requirements** (user stories, feature specs): files in `product/requirements/` if present.
   - **Security and compliance requirements**: files in `compliance/` if present; also the PRD › Data and Compliance section.
   - **The compliance mapping**: `compliance/mapping.md` if present, the table of which rule, ADR or test meets each control, so a decision starts from what is already claimed.
   Note any constraint or acceptance criterion an option must satisfy, and flag any conflict between a requirement and the reference architecture.
3. Classify it:
   - **An open choice:** the reference lists it in `reference/README.md` › Choices left open. Every option is within the architecture.
   - **A deviation:** an option would break a reference rule. Option 1 is then always "comply", with what that would take.
   - **A framework gap:** the reference is wrong or missing something for every project, not just this one. Say so; the human can take it to SaaSAllTheThings upstream. Until then it's handled here as a deviation.
   - **A requirements conflict:** the architecture-compliant option violates a stated requirement, or a requirement forces a deviation. Surface the conflict; the human resolves it.
4. **Look for research.** List `product/research/` for notes on the topic. A note whose Verified as of date is recent enough for its claims is evidence you can use; research only what has changed since.
5. **Research first when the options depend on facts you don't have,** such as what an Azure service supports, what it costs at this scale, or what the customer's security framework requires. A single fact one source settles you may check yourself. Anything larger goes to the `researcher`, as `research.md` › Starting research describes, so this session's context stays small.
   - Its note is evidence, and its recommendation is one option, shown with its reason like any other. The reference still has authority, and "comply" is still option 1 for a deviation.
   - Its ADR-ready summary is raw material for Record. The researcher never writes the ADR and never accepts it.

## Propose
1. **Surface the relevant context.** Before offering options, quote or summarise: the reference rule or heading in question (the authoritative text), the classification from Prepare (open choice, deviation, gap or requirements conflict), the title and status of any related ADRs, and the research on file for the topic (path, conclusion and Verified as of date). If a requirement conflicts with the architecture, state it explicitly. This lets the human see what they are deciding against before choosing.
2. Offer 2-4 options. For each: what it means for the code and the layers, effort (S, M or L as in `tasks.md` › Size, or a range of person-days for anything bigger), monthly Azure cost (`reference/cost.md`), risk, security and compliance impact, and how hard it is to undo.
3. Apply industry best practices as a standing check on every option, not just the reference architecture. The OWASP baseline (`rules.md` › Architecture in code) is not optional: every option states its effect on it, by OWASP item, in its security and compliance impact, and an option that deviates needs an ADR that names the item and why. Beyond it: principle of least privilege, defence in depth, zero trust (verify explicitly, use least privilege, assume breach), data minimisation, and any standard named in the compliance requirements (ISO 27001, SOC 2, GDPR, …). Flag any option that conflicts with a relevant practice; note which option strengthens the security or compliance posture.
4. Recommend one, with a one-line reason. Prefer complying; prefer the reversible option; prefer the option with the stronger security posture when effort is similar.
5. Wait for the human. Hold the answer in the conversation: nothing is written yet. If you had to interpret the answer, state your reading and ask them to confirm it.

## Summary and approval
Once the human has chosen, show one summary of everything Record will write, each as it will read, and wait. Write nothing until the human approves a summary of all of it, registered, shown and approved as `design.md` › Summary and approval says (an ADR that isn't `proposed`, all its lines, and the `todo` items are protected; a `proposed` ADR, the AGENTS.md lines and the compliance mapping rows are free); a chat message or an "Other" answer before then re-opens the options. The summary lists the ADR with its status, the exceptions, the TASKS.md items, the AGENTS.md lines and the compliance mapping rows, and a superseded ADR's new status. Inside another session (a product session, an integration, a drift reset, onboarding or the processing of workshop notes), it joins that session's summary.

## Record
Write these only after the approval is recorded, as the summary shows them.
1. **Write the ADR** from `.satt/templates/adr.md` as `adr/ADR-<n>-<slug>.md`, where `n` is one more than the highest existing number, with the status the summary names. An ADR is accepted only by the human's approval of the summary that lists it. The summary names each ADR with its status, and Record writes the ADR, its exceptions, the TASKS.md items, the AGENTS.md lines and the compliance mapping rows only after that approval. In Claude Code the hook still asks the human to confirm an edit that sets `Status: accepted`. When the decision followed research, end Context with the note's path, so later sessions reuse the evidence. A note's ADR-ready summary fills the template: its context, alternatives and recommendation go into Context and Options, and its consequences, assumptions and review or supersession triggers into Consequences. The note's decision is a recommendation: Decision records what the human chose.
2. **A deviation the check would fail** gets one `- Exception: <rule> <path pattern>` line per rule, as narrow as possible: the folder or file that deviates, never `**`. Exceptions apply only while the ADR is accepted.
3. **A temporary deviation** gets a TASKS.md item that removes it, named in the ADR's Consequences.
4. **Superseding:** a new ADR that replaces an old one says `Supersedes: ADR-<n>`, and the old one's status becomes `superseded by ADR-<m>`. Never edit an accepted ADR's decision.
5. **TASKS.md:** the items the decision creates, with `ADR: ADR-<n>`. A "Decide:" item it answers becomes `done`.
6. **AGENTS.md:** a decision that changes Layout or Project facts (the stack, a client's UI tech) is reflected there in the same change.
7. **Rejected:** if the human chooses to comply, either write no ADR (for a deviation that was only asked about) or record it with `Status: rejected` when the question is likely to come back.
8. **The compliance mapping.** When an accepted ADR meets or deviates from a requirement in `compliance/`, add or update that requirement's row in `compliance/mapping.md`: the control as the customer's framework names it, Met by (the ADR, and the rule or test), the label and where the evidence is. A deviation gets a row too, labelled `partial` or `unverified`, naming the ADR. The ten OWASP rows of the seed are the baseline and stay: update their Met by, Label and Evidence, never delete them. Never add a `direct` row without naming what meets it, and never mark a control met because a framework is named. Only the human confirms an `interpretive` or `direct` label.

## Finish
Run `bash tools/check.sh --architecture` to confirm the exceptions match what they should; an exception it shows must change is a change to the summary, so show it and wait for the approval again. Stage the ADR and the records and commit them at once as `docs: ADR-<n> <title>`, with the `Approved:` line that `bash tools/records.sh trailer` prints; the approval of the summary is the approval to commit.

Once the commit lands, tell the human to start the next topic in a fresh session, in Claude Code: `/clear`. The ADR, AGENTS.md and TASKS.md hold everything the next session needs; the conversation history is noise.
