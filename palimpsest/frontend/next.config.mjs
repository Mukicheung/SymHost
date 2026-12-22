/** @type {import('next').NextConfig} */
const nextConfig = {
  distDir: process.env.PALIMPSEST_NEXT_DIST ?? ".next",
  poweredByHeader: false,
  reactStrictMode: true
};

export default nextConfig;
