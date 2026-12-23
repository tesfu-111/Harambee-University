'use client';

import * as React from 'react';

export function Card({ className = '', ...props }: React.HTMLAttributes<HTMLDivElement>) {
  return (
    <div
      className={`rounded-2xl border border-[var(--border)] bg-[var(--card)] shadow-xs ${className}`}
      {...props}
    />
  );
}

export function Button({
  variant = 'primary',
  className = '',
  ...props
}: React.ButtonHTMLAttributes<HTMLButtonElement> & {
  variant?: 'primary' | 'outline' | 'gold' | 'destructive';
}) {
  const styles = {
    primary: 'bg-[#0A2472] text-white hover:bg-[#071A54]',
    gold: 'bg-[#F5C400] text-[#05133D] hover:bg-[#F5C400]',
    outline: 'border border-[var(--border)] bg-transparent hover:bg-black/5',
    destructive: 'bg-rose-700 text-white hover:bg-rose-800',
  }[variant];
  return (
    <button
      className={`inline-flex min-h-[40px] items-center justify-center gap-2 rounded-xl px-4 text-xs font-semibold transition-colors disabled:opacity-50 ${styles} ${className}`}
      {...props}
    />
  );
}

export function Input(props: React.InputHTMLAttributes<HTMLInputElement>) {
  return (
    <input
      {...props}
      className={`h-10 w-full rounded-xl border border-[var(--border)] bg-transparent px-3 text-sm outline-none focus:border-[#0A2472] ${props.className ?? ''}`}
    />
  );
}
