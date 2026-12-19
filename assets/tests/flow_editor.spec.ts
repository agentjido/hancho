import { expect, test } from "@playwright/test";

test("edit, publish, and review work through Hancho", async ({
  page,
  context,
}) => {
  const evidence = "Reviewed the release checklist in the browser.";
  const name = "Release review";

  await page.goto("/flows");
  await expect(
    page.getByRole("application", { name: "Workflow canvas" }),
  ).toBeVisible();
  await expect(page.getByText("hancho.review.decided")).toBeVisible();
  await page.getByLabel("Flow name").fill(name);
  await page.getByRole("button", { name: "Create from template" }).click();

  const secondTab = await context.newPage();
  await secondTab.goto("/flows");
  await secondTab.getByRole("button", { name, exact: true }).click();
  await secondTab.getByRole("button", { name: "Add evidence note" }).click();

  await page.getByRole("button", { name: "Add evidence note" }).click();
  await page.getByLabel("Note text").fill(evidence);
  await page.getByRole("button", { name: "Validate" }).click();
  await expect(page.getByRole("alert")).toContainText(
    "Connect exactly one evidence input",
  );
  await page
    .getByLabel("Evidence input")
    .selectOption({ label: "Prepare evidence" });
  const note = page.locator('.react-flow__node[data-id^="note-"]');
  const position = () => note.evaluate((node) => node.style.transform);
  const originalPosition = await position();
  await note.press("ArrowRight");
  await expect.poll(position).not.toBe(originalPosition);
  const movedPosition = await position();
  await page.getByLabel("Inspect step").selectOption({ label: "Review" });
  await page.getByLabel("Evidence input").selectOption({ label: evidence });
  await page.getByRole("button", { name: "Validate" }).click();
  await expect(page.getByRole("status")).toHaveText("Flow is valid.");
  await page.getByRole("button", { name: "Save draft" }).click();
  await expect(page.getByRole("status")).toHaveText("Draft saved.");

  await secondTab.getByRole("button", { name: "Save draft" }).click();
  await expect(secondTab.getByRole("alert")).toContainText(
    "This draft changed.",
  );
  await secondTab.close();

  await page.reload();
  await page.getByRole("button", { name, exact: true }).click();
  await page
    .getByLabel("Inspect step")
    .selectOption({ label: "Evidence note 1" });
  await expect(page.getByLabel("Note text")).toHaveValue(evidence);
  expect(await position()).toBe(movedPosition);
  await page.getByRole("button", { name: "Publish revision" }).click();
  await expect(page.getByRole("status")).toHaveText("Revision 1 published.");
  await page
    .getByRole("button", { name: "Set revision 1 as project default" })
    .click();
  await expect(page.getByRole("status")).toHaveText(
    "Revision 1 is the project default.",
  );

  await page.getByRole("link", { name: "Hancho", exact: true }).click();
  const release = page
    .getByRole("article")
    .filter({ hasText: "Verify a release checklist" });
  await release.getByRole("button", { name: "Start work" }).click();
  await release.getByRole("link", { name: "View flow run" }).click();
  await expect(
    page.getByText(name + " · Revision 1", { exact: true }),
  ).toBeVisible();
  await expect(
    page.getByRole("heading", { name: "Waiting for review" }),
  ).toBeVisible();
  const details = page.getByRole("complementary", { name: "Run details" });
  await expect(details).toContainText(evidence);
  await details.getByRole("button", { name: "Approve", exact: true }).click();
  await expect(
    details.getByRole("heading", { name: "Completed" }),
  ).toBeVisible();
  const receipt = await details
    .getByRole("link", { name: "Open receipt" })
    .getAttribute("href");
  const delivered = await page.request.get(receipt!);
  expect(delivered.ok()).toBeTruthy();
  expect(await delivered.json()).toMatchObject({
    order: { id: "software-1" },
    evidence: { artifact: expect.stringContaining(evidence) },
  });

  await page.getByRole("link", { name: "Hancho", exact: true }).click();
  const research = page
    .getByRole("article")
    .filter({ hasText: "Prepare a research brief outline" });
  await research.getByRole("button", { name: "Start work" }).click();
  await research.getByRole("link", { name: "View flow run" }).click();
  await details.getByRole("button", { name: "Reject", exact: true }).click();
  await expect(details.getByText("Rejected", { exact: true })).toBeVisible();
  await expect(details.getByRole("link", { name: "Open receipt" })).toHaveCount(
    0,
  );
  expect(
    (await page.request.get("/flow-api/runs/research-1/receipt")).status(),
  ).toBe(404);
});
