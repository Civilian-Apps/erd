import { z } from 'zod'
import { getCycle, getDashboard, listCycles } from '../../features/cycles/service.contract.js'
import { getObjective } from '../../features/objectives/service.contract.js'
import { getResult } from '../../features/results/service.contract.js'
import { getAction } from '../../features/actions/service.contract.js'
import { getNote, listNotes } from '../../features/notes/service.contract.js'
import {
  getSession,
  listSessions,
  readStoredSession,
} from '../../features/sessions/service.contract.js'
import { queryRecord } from '../../features/record-query/service.contract.js'
import { notesWidgetPayloadSchema, noteWidgetPayloadSchema } from '../../features/notes/outputs.js'
import { sessionDocumentWidgetPayloadSchema } from '../../features/sessions/outputs.js'
import {
  actionWidgetPayloadSchema,
  cycleWidgetPayloadSchema,
  dueActionsWidgetPayloadSchema,
  objectiveWidgetPayloadSchema,
  progressWidgetPayloadSchema,
  resultWidgetPayloadSchema,
  sessionWidgetPayloadSchema,
} from '../projections.js'
import { idSchema } from '../schemas.js'
import { READ_ONLY_ANNOTATIONS } from './annotations.js'
import { adapted, defineTool } from './types.js'

const card = <N extends string, S extends z.ZodRawShape>(name: N, shape: S) =>
  z.strictObject({ operation: z.literal(name), ...shape })

/** One operation per product widget, named by its widget ID. */
export const widgetDataInput = z.discriminatedUnion('operation', [
  card('progress', {}),
  card('objective', { id: idSchema }),
  card('result', { id: idSchema }),
  card('due_actions', {}),
  card('action', { id: idSchema }),
  card('notes', {}),
  card('note', { id: idSchema }),
  card('session', { id: idSchema.optional().describe('Omit for the session list variant.') }),
  card('session_document', { id: idSchema, document: z.enum(['briefing', 'summary']) }),
  card('cycle', { id: idSchema.optional().describe('Omit for the cycle list variant.') }),
])

export const widgetDataOutput = z.union([
  progressWidgetPayloadSchema,
  objectiveWidgetPayloadSchema,
  resultWidgetPayloadSchema,
  dueActionsWidgetPayloadSchema,
  actionWidgetPayloadSchema,
  notesWidgetPayloadSchema,
  noteWidgetPayloadSchema,
  sessionWidgetPayloadSchema,
  sessionDocumentWidgetPayloadSchema,
  cycleWidgetPayloadSchema,
])

export const widgetDataTool = defineTool({
  collection: 'widget',
  name: 'widget_data' as const,
  visibility: ['app'],
  serviceBinding: {
    projection:
      "Return the widget payload from the same read the widget's page uses, bounded by the payload schema.",
    status: 'planned',
    operations: {
      progress: adapted(getDashboard),
      objective: adapted(getObjective),
      result: adapted(getResult),
      due_actions: adapted(queryRecord),
      action: adapted(getAction),
      notes: adapted(listNotes),
      note: adapted(getNote),
      session: adapted(getSession, listSessions),
      session_document: adapted(readStoredSession),
      cycle: adapted(getCycle, listCycles),
    },
  },
  title: 'Widget data',
  description: `Card-only read that loads a widget's page data after the card renders. Not for the model: use the entity readers and record_query to answer questions.`,
  inputSchema: widgetDataInput,
  outputSchema: widgetDataOutput,
  scope: 'coach:read',
  annotations: READ_ONLY_ANNOTATIONS,
  readiness: 'contract-only',
  specification: 'docs/ARCHITECTURE-DOC.md#widget-data-flow',
})
