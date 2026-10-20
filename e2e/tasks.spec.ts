import { expect, test } from '@playwright/test'
import { freshApp, table } from './helpers'

type Task = { id: string; title: string; status: string; projectId?: string; dueDate?: string }

test('tasks & projects: consistent status across views, real progress, confirmations', async ({ page }) => {
  await freshApp(page, '/projects')
  await page.getByRole('button', { name: 'New project' }).click()
  await page.getByLabel('Project name').fill('SAT prep')
  await page.getByLabel('Project name').blur()
  for (const t of ['Math practice test', 'Reading section', 'Vocab list']) {
    await page.getByPlaceholder('Add a task to this project').fill(t)
    await page.getByPlaceholder('Add a task to this project').press('Enter')
  }
  await expect(page.getByTestId('task-row')).toHaveCount(3)
  await expect(page.getByText('0 of 3 tasks (0%)')).toBeVisible()

  // Complete one in the project view → progress derives from real data
  await page.getByRole('checkbox', { name: /Complete “Math practice test”/ }).click()
  await expect(page.getByText('1 of 3 tasks (33%)')).toBeVisible()

  // Same status in Tasks → Completed and By project views
  await page.getByRole('link', { name: 'Tasks' }).click()
  await page.getByRole('tab', { name: 'Completed' }).click()
  await expect(page.getByTestId('task-row')).toHaveCount(1)
  await expect(page.getByTestId('task-row')).toContainText('Math practice test')
  await page.getByRole('tab', { name: 'By project' }).click()
  await expect(page.getByTestId('task-row')).toHaveCount(2)

  // Uncomplete from the Completed view → back to open everywhere
  await page.getByRole('tab', { name: 'Completed' }).click()
  await page.getByRole('checkbox', { name: /not done/ }).click()
  await expect.poll(async () => (await table<Task>(page, 'tasks')).filter((t) => t.status === 'done').length).toBe(0)

  // Today view quick add sets a due date of today
  await page.getByRole('tab', { name: 'Today' }).click()
  await page.getByLabel('Quick add task').fill('Email tutor')
  await page.getByLabel('Quick add task').press('Enter')
  const tasks = await table<Task>(page, 'tasks')
  expect(tasks.find((t) => t.title === 'Email tutor')?.dueDate).toMatch(/^\d{4}-\d{2}-\d{2}$/)

  // Destructive action requires confirmation; cancel keeps the task
  await page.getByTestId('task-row').first().click()
  await page.getByRole('dialog').getByRole('button', { name: 'Delete' }).click()
  await page.getByRole('dialog', { name: 'Delete this task?' }).getByRole('button', { name: 'Cancel' }).click()
  expect(await table(page, 'tasks')).toHaveLength(4)
})
