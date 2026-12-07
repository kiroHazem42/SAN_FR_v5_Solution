# Full Read Alliance Summary, version 5 (ask once)

An Agentforce employee agent for Sanofi MyAlliance. It writes the Alliance Summary of one Contract File from **every** document read in full, plus the MyAlliance record.

- The user asks once: "Alliance summary for MAC…".
- Background jobs read every document with GPT-4.1, in parts of up to 100,000 characters.
- Code writes the 12 sections and assembles the summary.
- A card in the chat shows the reading, then the writing, then the summary, without the user asking again.

**Explanation with diagrams:** open [`00_Explained/SAN_FR_v5_Explained.html`](00_Explained/SAN_FR_v5_Explained.html) in a browser (download the file first; GitHub shows only its source). An online copy is at https://claude.ai/artifact/GPJhpzZJxSsdbZUHmYraoJ; ask the repository owner for access.

## What version 5 changes compared with version 4

The reading, notes, writing and summary are the same code as in version 4. Version 5 changes only how the user is answered:

| Moment | Version 4 | Version 5 |
|---|---|---|
| First answer, documents still being read | status `PREPARING`; "Please stay in this chat" | status `SUMMARY_CARD` at once; "you do not need to ask again" |
| Every document is read | bell + pop-up: "ask again" | bell: "appears in the agent chat by itself". If the card is not on screen, the utility bar opens the agent and asks for the user. The pop-up is only the fallback |
| A section or a question | `PREPARING` while reading, then the answer | unchanged |

## Repository layout: one folder per step, in the order of use

Each numbered folder is a Salesforce package directory (see `sfdx-project.json`), so the repository deploys as it is.

| Folder | What happens | Components |
|---|---|---|
| `01_Agent` | The user asks once. The agent calls 2 actions and replies with the action's message. | Agent `SAN_AllianceSummaryFR_5` (Agent Script), action description `SAN_FR_Get_Alliance_Digest_V5` |
| `02_Find_Contract_File` | Finds the alliance the user can open and reads its MyAlliance tabs. | `SAN_GetAllianceSummaryData` |
| `03_Get_Alliance_Digest` | The action: counts what is read, starts the reading, and returns the card at once (ask once). | `SAN_FR_GetAllianceDigest` |
| `04_Plan_Parts` | Lists the files (user's access), gets chunk sizes from Data 360, cuts parts of up to 100,000 characters, one record per part. | `SAN_FR_Planner`, `SAN_FR_Data360`, `SAN_FR_Settings`, `SAN_FR_Setting__mdt` + record `Default`, `SAN_FR_Doc_Extract__c` |
| `05_Read_Parts` | 6 background job chains. Each run reads one part with GPT-4.1 and saves its notes, every line labelled with a topic code. | `SAN_FR_ExtractJob`, `SAN_FR_Llm`, `SAN_FR_Items` |
| `06_Card` | The chat card: reading progress, then writing progress, then the summary. Its 10-second check also starts the writing. | `SAN_FR_SummaryCard`, `SAN_FR_SummaryController`, `SAN_FR_ReadingCard`, `SAN_FR_ReadyController`, LWC `sanFrSummaryCard` and `sanFrReadingCard` + their Lightning types |
| `07_Notify_User` | Remembers who waits. When the reading ends: bell notification and platform event. If the card is not on screen, the utility bar asks the agent for the user; the pop-up is the fallback. | `SAN_FR_Notifier`, `SAN_FR_WaitController`, `SAN_FR_Read_Request__c`, `SAN_FR_Summary_Ready__e`, notification type `SAN_FR_Summary_Ready`, LWC `sanFrReadyNotifier` + `sanFrReadyModal`, 2 utility bars |
| `08_Write_Summary` | Files the notes by topic, writes each of the 12 sections with GPT-4.1, checks them, and assembles the summary. | `SAN_FR_SummaryService`, `SAN_FR_SummaryJob`, `SAN_FR_SummaryBuilder`, `SAN_FR_Summary_Part__c` |
| `09_Access` | Rights for users and access to the agent. | `SAN_FR_Access`, `SAN_FR_Agent_Access` |
| `10_Admin_Data_Viewer` | App to look at the records (notes, summary parts, requests). Not used by the agent. | app `SAN_FR_Full_Read_Data`, 3 tabs, 3 layouts, `SAN_FR_Data_Viewer` |
| `11_Tests` | Apex tests. | `SAN_FR_Test`, `SAN_FR_V2Test`, `SAN_FR_V3Test`, `SAN_FR_V4Test`, `SAN_FR_V5Test`, `SAN_GetAllianceSummaryDataTest` |

Shared classes serve several steps: `SAN_FR_Data360` also reads the text in step 05, `SAN_FR_Items` also files the notes in step 08, and `SAN_FR_ReadyController` also serves the utility bar in step 07.

The classes also keep the code paths of agent versions 1 to 4 (chosen by the action input `presentation`). That is why the V2–V4 tests are included: they cover code that version 5 shares. The agent files of versions 1 to 4 are not in this repository.

## What the target org needs first (not in this repository)

- **MyAlliance data model:** `Contract__c` (Contract File) and its related objects (assets, stakeholders, provisions, activities and others). They are read in the user's permissions.
- **Data 360 search index** `SAN_Contract_Docs_v2`, with the chunk object `SAN_Contract_Docs_v2_chunk__dlm` in data space `default`, indexing the Contract File documents. It is only read, never changed. Its names are set in `04_Plan_Parts/customMetadata/SAN_FR_Setting.Default.md-meta.xml`.
- **Generative AI turned on, with the model `sfdc_ai__DefaultGPT41` (GPT-4.1)** available to the Salesforce Models API. No extra licence is needed. Each call is metered in Einstein Requests or Flex Credits (Setup → Digital Wallet).
- **Agentforce** (employee agents) turned on.
- **Utility bars:** the flow `X2_app_access`, used by both utility bars in `07_Notify_User`. Deploying these two utility bars replaces the org's copies of `Bali_Admin_App_UtilityBar1` and `Bali_Partnering_App_UtilityBar`.
- **Users of the agent** also need Apex access to `SAN_GetAllianceSummaryData`. In the Sanofi sandbox this comes from the permission set `SAN_Contract_Summary_Access`, which is not part of this repository.

## Deploy

You need the Salesforce CLI (`sf`) and a login to the org:

```bash
sf org login web --alias my-org --instance-url https://test.salesforce.com
```

**1. Check without changing anything** (dry run with the tests):

```bash
sf project deploy start --dry-run --target-org my-org \
  -d 01_Agent/genAiFunctions -d 02_Find_Contract_File -d 03_Get_Alliance_Digest -d 04_Plan_Parts \
  -d 05_Read_Parts -d 06_Card -d 07_Notify_User -d 08_Write_Summary -d 09_Access \
  -d 10_Admin_Data_Viewer -d 11_Tests \
  --test-level RunSpecifiedTests --tests SAN_FR_Test --tests SAN_FR_V2Test --tests SAN_FR_V3Test \
  --tests SAN_FR_V4Test --tests SAN_FR_V5Test --tests SAN_GetAllianceSummaryDataTest
```

**2. Deploy:** run the same command without `--dry-run`.

If the agent `SAN_AllianceSummaryFR` does not exist yet in the org, leave out `09_Access/permissionsets/SAN_FR_Agent_Access.permissionset-meta.xml` now. Deploy it after step 3, because it gives access to that agent. It needs API version 66 or later, which this project uses.

**3. The agent.** It is published, not deployed:

```bash
sf agent validate authoring-bundle --api-name SAN_AllianceSummaryFR_5 --target-org my-org
sf agent publish authoring-bundle --api-name SAN_AllianceSummaryFR_5 --target-org my-org
sf agent activate --api-name SAN_AllianceSummaryFR --target-org my-org   # choose the new version
```

In the Sanofi sandbox, version 5 is already published and active, so step 3 is not needed there.

**4. After deploying:**

- Assign `SAN_FR_Access` and `SAN_FR_Agent_Access` to the users. Assign `SAN_FR_Data_Viewer` to admins who want to look at the records.
- Users work in an app whose utility bar has the item **Alliance Summary status**.
- In the Agentforce panel, select **Alliance Summary (Full Read)** and ask: `Alliance summary for MAC…`.

## Run the tests only

```bash
sf apex run test --target-org my-org --code-coverage --result-format human --wait 20 \
  --class-names SAN_FR_Test --class-names SAN_FR_V2Test --class-names SAN_FR_V3Test \
  --class-names SAN_FR_V4Test --class-names SAN_FR_V5Test --class-names SAN_GetAllianceSummaryDataTest
```

## Settings

`04_Plan_Parts/customMetadata/SAN_FR_Setting.Default.md-meta.xml`:

| Setting | Value |
|---|---|
| Model | `sfdc_ai__DefaultGPT41` |
| Part size | 100,000 characters |
| Parallel jobs | 6 |
| Attempts per part and per section | 3 |
| Notes cap | 3,000,000 characters |
| Data 360 | chunk object `SAN_Contract_Docs_v2_chunk__dlm`, data space `default` |

## AI usage per summary (estimate, two documents of 500,000 characters)

| | First time | Same user again | Another user |
|---|---|---|---|
| AI calls | 24 (12 reads, 12 writes) | 0 | 12 (writes) |
| Tokens sent / written | ≈ 410,000 / 125,000 | 0 | ≈ 140,000 / 25,000 |
| Time | ≈ 2–3 min | instant | ≈ 35 s – 1 min |

## Not in this repository

- Contract documents, test documents, quality checks and summaries: they contain contract content and stay out of Git.
- The Data 360 configuration and the MyAlliance data model.
- Agent versions 1 to 4.

## For the maintainer

The source of truth is the main project's `force-app`. `refresh.ps1` rebuilds the numbered folders from it; it needs the main project folder as the parent of this one. After a refresh, check the changes, then commit and push.
