import type { Metadata } from "next";

import "./globals.css";

export const metadata: Metadata = {
  title: "留白 Palimpsest",
  description: "Local-first personal knowledge and diary reader"
};

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="zh-CN">
      <body>{children}</body>
    </html>
  );
}
