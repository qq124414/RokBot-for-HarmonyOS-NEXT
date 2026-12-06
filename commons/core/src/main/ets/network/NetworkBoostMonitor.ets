import { netHandover, netQuality } from '@kit.NetworkBoostKit';
import { CoreLogger } from '../store/CoreLogger';
import { TransportState } from '../types/RokTypes';

export interface NetworkBoostSink {
  diagnostic: (name: string, detail: string) => void;
  recovered: () => void;
  handover: () => void;
}

export class NetworkBoostMonitor {
  private readonly sink: NetworkBoostSink;
  private readonly degradedScenes: Set<netQuality.PathType> = new Set<netQuality.PathType>();
  private readonly stalledLinks: Set<netQuality.PathType> = new Set<netQuality.PathType>();
  private readonly unsubscribe: Array<() => void> = [];
  private stopped: boolean = false;
  private lastQoeType?: netQuality.QoeType;

  private constructor(sink: NetworkBoostSink) { this.sink = sink; }

  static subscribe(sink: NetworkBoostSink): NetworkBoostMonitor | undefined {
    try {
      if (typeof canIUse === 'function' && canIUse('SystemCapability.Communication.NetworkBoost.Core')) {
        const monitor = new NetworkBoostMonitor(sink);
        monitor.register();
        return monitor;
      }
    } catch (error) { CoreLogger.warn('network', 'NetworkBoost', error as Error); }
    return undefined;
  }

  private register(): void {
    const onHandover = (info: netHandover.HandoverInfo): void => {
      if (!this.stopped && info.handoverComplete) this.sink.handover();
    };
    const onScenes = (scenes: Array<netQuality.NetworkScene>): void => {
      if (this.stopped) return;
      const previous = this.degraded();
      let reason: string = '';
      for (const item of scenes) {
        if (item.scene === 'normal') {
          this.degradedScenes.delete(item.pathType);
          this.stalledLinks.delete(item.pathType);
        } else if (item.scene === 'weakSignal' || item.scene === 'congestion' || item.scene === 'frequentHandover') {
          this.degradedScenes.add(item.pathType);
          reason = item.scene;
        }
      }
      this.noteTransition(previous, reason, 'normal', true);
    };
    const onQos = (samples: Array<netQuality.NetworkQos>): void => {
      if (this.stopped) return;
      const previous = this.degraded();
      for (const item of samples) {
        if (item.linkDownBandwidth === 0) this.stalledLinks.add(item.pathType);
        else if (item.linkDownBandwidth > 0) this.stalledLinks.delete(item.pathType);
      }
      this.noteTransition(previous, 'zero downlink', 'downlink restored', false);
    };
    try {
      netHandover.on('handoverChange', onHandover);
      this.unsubscribe.push((): void => netHandover.off('handoverChange', onHandover));
    } catch (error) { CoreLogger.warn('network', 'handoverChange', error as Error); }
    try {
      netQuality.on('netSceneChange', onScenes);
      this.unsubscribe.push((): void => netQuality.off('netSceneChange', onScenes));
    } catch (error) { CoreLogger.warn('network', 'netSceneChange', error as Error); }
    try {
      netQuality.on('netQosChange', onQos);
      this.unsubscribe.push((): void => netQuality.off('netQosChange', onQos));
    } catch (error) { CoreLogger.warn('network', 'netQosChange', error as Error); }
  }

  private degraded(): boolean { return this.degradedScenes.size > 0 || this.stalledLinks.size > 0; }

  private noteTransition(previous: boolean, reason: string, recovery: string, normalScene: boolean): void {
    const degraded = this.degraded();
    if (degraded === previous) return;
    this.sink.diagnostic(degraded ? 'qualityDegraded' : 'qualityRecovered', degraded ? reason : recovery);
    if (!degraded && normalScene) this.sink.recovered();
  }

  reportTransport(state: TransportState): void {
    if (this.stopped || (state !== 'online' && state !== 'reconnecting' && state !== 'offline')) return;
    const isGood = state === 'online';
    const qoeType: netQuality.QoeType = isGood ? 'good' : (state === 'offline' ? 'noData' : 'unknown');
    if (this.lastQoeType === qoeType) return;
    this.lastQoeType = qoeType;
    const appQoe: netQuality.AppQoe = { serviceType: 'default', qoeType: qoeType };
    try { netQuality.reportQoe(appQoe); } catch (error) { CoreLogger.warn('network', 'reportQoe', error as Error); }
  }

  stop(): void {
    this.stopped = true;
    for (const off of this.unsubscribe) {
      try { off(); } catch (error) { CoreLogger.warn('network', 'unsubscribe', error as Error); }
    }
    this.unsubscribe.length = 0;
  }
}
