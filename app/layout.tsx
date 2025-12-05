import type { Metadata } from 'next'
import { Inter } from 'next/font/google'
import './globals.css'
import { Providers } from './providers'

const inter = Inter({ subsets: ['latin'] })

export const metadata: Metadata = {
  title: 'Veil Hub - The Final DeFi Organism',
  description: 'The most powerful, most sustainable, most user-aligned DeFi super-protocol ever built.',
}

export default function RootLayout({
  children,
}: {
  children: React.ReactNode
}) {
  return (
    <html lang="en" className="dark">
      <body className={`${inter.className} bg-black text-green-400 min-h-screen`}>
        <Providers>
          {children}
        </Providers>
      </body>
    </html>
  )
}