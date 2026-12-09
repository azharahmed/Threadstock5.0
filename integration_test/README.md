# ThreadStock automated tests

Double-click **`RUN_TESTS.bat`** in the project root. The ThreadStock desktop app opens by itself, clicks
and types through the screens, and when it is finished an HTML report opens in your browser
(`test_reports\latest\report.html`).

`RUN_SMOKE_TEST.bat` is the quick version: login / sign-up / forgot-password screens only, no backend changes.

## One-time setup (full run)

1. Create a **separate, empty Supabase project** for testing (the run creates accounts, products, stock and sales).
2. Apply your migrations to it (`supabase/migrations/*.sql`, in order).
3. In that project: *Authentication → Sign In / Providers → Email*: keep **Enable Email provider** and
   **Allow new users to sign up** ON, and turn **Confirm email** OFF (the tests sign up a brand-new user on every run).
   Test e-mails use `@mailinator.com` (`email_domain` in `test_settings.json`); Supabase rejects reserved domains such as `example.com`.
4. Run `RUN_TESTS.bat`. The first time it creates `integration_test\test_settings.json` and opens it:
   paste the test project's URL and `sb_publishable_...` key. Run it again.

The runner temporarily swaps `config\supabase.local.json` for the test project and puts your original back
afterwards. It refuses to run if the test project is the same as your normal one.

## What runs

| Area | What it checks |
|---|---|
| Startup | Config loads, Supabase connects, login screen shows |
| Auth screens | Every login / OTP / forgot-password / sign-up field, validation message, show-hide button, link |
| Sign-up & onboarding | Creates a fresh account and walks the onboarding steps to the dashboard |
| Inventory import | Runs the Import Inventory wizard with `docs/sample_data/ThreadStock_Sample_Inventory_Import.xlsx` (and its CSV twin): upload, column mapping, validation, review, start import, then checks the database; also bad rows and unusable files |
| Retail-chain scenario | 10 stores, 20 products with pictures (from `test_assets/product_images`), 10 invited employees (Cashiers, Store Managers, Inventory Staff), stock shipped to every store, ~30 sales with different payment methods and discounts, holds, damage, customer returns and a replacement, deactivating / removing / re-roling employees, a race for the last unit, a full ledger-vs-stock reconciliation, and checks in the real app screens |
| Collections, Attributes, Suppliers | Create / rename / delete, blank and duplicate names, database rules, cashier permissions, products keep existing when a collection is deleted, and the real screens: lists, search, Add dialogs with validation, edit and delete from the row menu, supplier profile tabs |
| Transfers, Purchasing | Backend availability, the screens open cleanly, forms show real stores and suppliers, and "Save Draft" / "Create PO" / "Ship Transfer" are checked against the database so a success message without a saved record fails |
| UI layout (overflow) | Every sidebar page at 6 window sizes (1920x1080 down to 600x900) plus the main dialogs and forms at three sizes and every page at 140% text size; any overflowing widget is a failure with its file and line |
| App screens | Opens each sidebar page, then **taps every button and types into every text field** it finds, including inside dialogs and one level of sub-screens |
| Business logic | Sales, tax quote, discounts, holds, stock adjustments, damaged stock, stock counts, permissions (calls the database functions directly) |

## Reading the report

* **Working** – the check passed.
* **Not working** – wrong result, crash, or a raw technical error shown to the user.
* **Check** – no visible reaction after a tap (possible dead button), layout overflow, or an error text on screen.
  Some are fine (e.g. a "Copy" button) – verify by hand.
* **Skipped** – disabled control, or blocked because an earlier step failed.
  Buttons that end the session or open Windows dialogs (sign out, upload, print, download, export, share) are never pressed.

Failures include a screenshot. Everything is also in `results.json` and `run.log` next to the report.

## Options (`test_settings.json`)

`max_buttons_per_screen`, `max_fields_per_screen`, `crawl_depth` (0 = only the page itself, 1 = also dialogs and
sub-screens, 2 = one level deeper – slower).
By default the full run **skips the login / sign-up / forgot-password screen tests** (`auth`); it still signs up a new account through the sign-up form.
Choose parts yourself: `RUN_TESTS.bat -Suites auth,onboarding,app,backend` (names: `auth`, `onboarding`, `import`, `scenario`, `masterdata`, `logistics`, `app`, `layout`, `backend`).
