import QRCode from "qrcode";

export const toDataUrlImpl = (text: string): Promise<string> => QRCode.toDataURL(text, { errorCorrectionLevel: "L", margin: 2 });
