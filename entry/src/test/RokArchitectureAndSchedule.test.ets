import { describe, it, expect } from '@ohos/hypium';
import { MockKit, when } from '@ohos/hamock';
import {
  buildCronFromPreset,
  countActiveAutomations,
  formatScheduleHumanText,
  isValidFiveFieldCron,
  parseScheduleToEditorPreset
} from '../main/ets/features/automations/AutomationScheduleHelper';
import {
  detectCodeLanguage,
  extractInlineHtmlBlock,
  parseDelimitedTable,
  tokenizeCodeLines
} from '../main/ets/components/common/RokCodeHighlighter';
import {
  normalizeMarkdownPreviewLine,
  parseInlineMarkdown,
  parseMarkdownBlocks
} from '../main/ets/components/markdown/RokMarkdownParser';
import { normalizeAvatarMoodState } from '../main/ets/components/common/RokAvatar';
import { AgentAutomationItem } from '@rokbot/core';

export default function rokArchitectureAndScheduleTest(): void {
  describe('RokArchitectureAndScheduleSuite', () => {
    it('validates_and_roundtrips_five_field_cron_presets', 0, () => {
      expect(isValidFiveFieldCron('0 9 * * *')).assertTrue();
      expect(isValidFiveFieldCron('*/15 * * * 1-5')).assertTrue();
      expect(isValidFiveFieldCron('60 9 * * *')).assertFalse();

      const preset = parseScheduleToEditorPreset('cron', '15 8 * * 1-5');
      expect(preset.mode).assertEqual('weekly');
      expect(preset.hour).assertEqual(8);
      expect(preset.minute).assertEqual(15);
      const rebuilt = buildCronFromPreset('weekly', 8, 15, [1, 2, 3, 4, 5], '1h', '');
      expect(rebuilt).assertEqual('15 8 * * 1-5');
      expect(formatScheduleHumanText('cron', '0 9 * * *', true)).assertEqual('每天 09:00');
    });

    it('counts_enabled_automations_accurately', 0, () => {
      const sample: Array<AgentAutomationItem> = [
        {
          id: 'a1', name: 'Daily', prompt: 'Run', isEnabled: true,
          triggerType: 'cron', schedule: '0 9 * * *', timeZone: '',
          createdAtMs: 0, lastRunAtMs: 0, lastRunStatus: '', recentRuns: []
        },
        {
          id: 'a2', name: 'Paused', prompt: 'Skip', isEnabled: false,
          triggerType: 'webhook', schedule: '', timeZone: '',
          createdAtMs: 0, lastRunAtMs: 0, lastRunStatus: '', recentRuns: []
        }
      ];
      expect(countActiveAutomations(sample)).assertEqual(1);
    });

    it('parses_markdown_cjk_emphasis_and_code_tokens', 0, () => {
      const spans = parseInlineMarkdown(normalizeMarkdownPreviewLine('### 完成 **1160 分** `OK`'));
      expect(spans.length > 0).assertTrue();
      const blocks = parseMarkdownBlocks('#### 标题\n\n$$\nE = mc^2\n$$\n\n- [x] 已完成');
      expect(blocks.length).assertEqual(3);
      expect(blocks[0].kind).assertEqual('heading');
      expect(blocks[1].kind).assertEqual('math');
      expect(blocks[1].text).assertEqual('E = mc^2');

      expect(detectCodeLanguage('main.ets').id).assertEqual('arkts');
      const lines = tokenizeCodeLines('const x: number = 1;', 'arkts');
      expect(lines.length).assertEqual(1);
      const csv = parseDelimitedTable('a,b\n1,2', false);
      expect(csv.length).assertEqual(2);
      expect(extractInlineHtmlBlock('```html\n<html></html>\n```')).assertEqual('<html></html>');
    });

    it('supports_hamock_verification_for_service_collaborators', 0, () => {
      class SampleCollaborator {
        computeLabel(code: string): string {
          return code;
        }
      }
      const mocker = new MockKit();
      const target = new SampleCollaborator();
      const mockFn = mocker.mockFunc(target, target.computeLabel);
      when(mockFn)('arkts').afterReturn('ArkTS V2');
      expect(target.computeLabel('arkts')).assertEqual('ArkTS V2');
      mocker.clear(target);
    });

    it('normalizes_avatar_mood_states_deterministically', 0, () => {
      expect(normalizeAvatarMoodState('streaming')).assertEqual('working');
      expect(normalizeAvatarMoodState('awaiting')).assertEqual('idle');
      expect(normalizeAvatarMoodState('approval')).assertEqual('waiting');
      expect(normalizeAvatarMoodState('celebrating')).assertEqual('happy');
    });
  });
}
