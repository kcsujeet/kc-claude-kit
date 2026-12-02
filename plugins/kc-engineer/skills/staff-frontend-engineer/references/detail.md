# kc-engineer:staff-frontend-engineer detail

### Who owns the state

- A footer button must be disabled while a form further down the page has unsaved edits. The drilled version adds `hasUnsavedEdits` to the form, to three components between them and to the button, so each one knows about a form it never renders. The owned version keeps the form state in the component that renders both (a form provider, a store), and the button takes an override (`submitButtonProps={{ disabled: isDirty }}`).
- React: the parent calls `useForm` and wraps both parts in `FormProvider`; the details read `useFormContext` and the parent reads `formState.isDirty`.
- Vue: the parent `provide`s the form state; the details `inject` it; the button gets `v-bind="submitButtonProps"`.
- Svelte: the parent holds a store; the details write it and the parent reads it; the button spreads `{...submitButtonProps}`.

### Shared components stay generic

- A shared component grows by exposing what a caller may override, not by learning about each caller. A `disabledWhileSaving` flag on a shared dialog is one caller's feature; a `confirmButtonProps` prop is the dialog's own surface.
