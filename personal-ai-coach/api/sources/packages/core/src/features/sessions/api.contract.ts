import * as inputs from './inputs.js'
import { getSession, listSessions } from './service.contract.js'
import { apiProcedure, defineServiceApi } from '../../shared/api/contract-base.js'
import { sessionDetailSchema } from '../../shared/projections.js'
import { pageSchema } from '../../shared/schemas.js'
import { sessionSchema } from './records.js'

export const sessionsContract = {
  list: defineServiceApi(
    listSessions,
    apiProcedure
      .route({ summary: 'List coaching sessions' })
      .meta({
        access: 'retained-read',
        implementation: 'contract-only',
      })
      .input(inputs.listSessionsInput)
      .output(pageSchema(sessionSchema)),
  ),
  get: defineServiceApi(
    getSession,
    apiProcedure
      .route({ summary: 'Read coaching session details' })
      .meta({
        access: 'retained-read',
        implementation: 'contract-only',
      })
      .input(inputs.getSessionInput)
      .output(sessionDetailSchema),
  ),
}
