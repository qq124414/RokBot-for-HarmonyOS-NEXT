export const tailcatIdentity: () => string;
export const tailcatStart: (configJson: string) => string;
export const tailcatStatus: (handle: number) => string;
export const tailcatStop: (handle: number) => void;
export const vncBridgeStart: (configJson: string) => string;
export const vncBridgeUpdate: (configJson: string) => string;
export const vncBridgeStatus: () => string;
export const vncBridgeStop: () => void;
