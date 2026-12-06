import { FormExtensionAbility, formBindingData, formInfo, formProvider } from '@kit.FormKit';
import { Want } from '@kit.AbilityKit';
import {
  readWidgetSnapshotJsonSync,
  rememberTrackedFormIdSync
} from '@rokbot/core/src/main/ets/store/FormSnapshotBridge';

// IMPORTANT: FormExtensionAbility must NOT import AudioKit, CameraKit, MediaKit, or BackgroundTasksKit.
export default class RokFormExtensionAbility extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    const rawId = want.parameters?.[formInfo.FormParam.IDENTITY_KEY];
    if (typeof rawId === 'string') {
      rememberTrackedFormIdSync(this.context, rawId, false);
    }
    return formBindingData.createFormBindingData(readWidgetSnapshotJsonSync(this.context));
  }

  onUpdateForm(formId: string): void {
    const data = formBindingData.createFormBindingData(readWidgetSnapshotJsonSync(this.context));
    void formProvider.updateForm(formId, data);
  }

  onRemoveForm(formId: string): void {
    rememberTrackedFormIdSync(this.context, formId, true);
  }

  onAcquireFormState(_want: Want): formInfo.FormState {
    return formInfo.FormState.READY;
  }
}
