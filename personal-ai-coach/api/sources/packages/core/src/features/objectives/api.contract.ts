import * as inputs from './inputs.js'
import {
  createObjective,
  deleteObjective,
  getObjective,
  previewObjectiveDeletion,
  updateObjective,
} from './service.contract.js'
import { objectiveDeletionPreviewSchema } from './outputs.js'
import { objectiveDetailSchema, objectiveWriteResultSchema } from '../../shared/projections.js'
import { apiProcedure, defineServiceApi } from '../../shared/api/contract-base.js'
import { deleteResultSchema, pageSchema } from '../../shared/schemas.js'
import { objectiveSchema } from './records.js'

export const objectivesContract = {
  preview_deletion: defineServiceApi(
    previewObjectiveDeletion,
    apiProcedure
      .route({
        summary: 'Preview objective deletion impact',
        description:
          'Return the complete deletion impact and an impact token. Read-only; fails closed when complete impact cannot be established.',
      })
      .meta({
        access: 'entitled-write',
        implementation: 'contract-only',
      })
      .input(inputs.previewObjectiveDeletionInput)
      .output(objectiveDeletionPreviewSchema),
  ),

  create: defineServiceApi(
    createObjective,
    apiProcedure
      .route({ summary: 'Add objective' })
      .meta({
        access: 'entitled-write',
        implementation: 'contract-only',
      })
      .input(inputs.orpcCreateObjectiveInput)
      .output(objectiveWriteResultSchema),
  ),
  get: defineServiceApi(
    getObjective,
    apiProcedure
      .route({ summary: 'Read objective details' })
      .meta({
        access: 'retained-read',
        implementation: 'contract-only',
      })
      .input(inputs.getObjectiveInput)
      .output(objectiveDetailSchema),
  ),
  update: defineServiceApi(
    updateObjective,
    apiProcedure
      .route({ summary: 'Edit objective' })
      .meta({
        access: 'entitled-write',
        implementation: 'contract-only',
      })
      .input(inputs.updateObjectiveInput)
      .output(objectiveWriteResultSchema),
  ),
  delete: defineServiceApi(
    deleteObjective,
    apiProcedure
      .route({
        summary: 'Delete objective',
        description:
          'Permanently delete an owned objective after the person confirms the previewed impact. The impact is recomputed in the transaction; a changed impact is refused.',
      })
      .meta({
        access: 'entitled-write',
        implementation: 'contract-only',
      })
      .input(inputs.deleteObjectiveInput)
      .output(deleteResultSchema),
  ),
}
