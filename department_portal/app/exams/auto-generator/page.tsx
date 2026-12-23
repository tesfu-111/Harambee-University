'use client';

import React, { useState } from 'react';
import { Sparkles, Send } from 'lucide-react';

const DEFAULT_SLOTS = [
  { id: 'slot-1', label: '08:00 AM - 10:00 AM', start_time: '08:00:00', end_time: '10:00:00' },
  { id: 'slot-2', label: '02:00 PM - 04:00 PM', start_time: '14:00:00', end_time: '16:00:00' },
  { id: 'slot-3', label: '04:00 PM - 06:00 PM', start_time: '16:00:00', end_time: '18:00:00' },
];

export default function AutomaticExamScheduleGeneratorPage() {
  const [dates, setDates] = useState<string[]>(['2026-12-22', '2026-12-23']);
  const [selectedSlots, setSelectedSlots] = useState<string[]>(DEFAULT_SLOTS.map((s) => s.id));
  const [generated, setGenerated] = useState<any[]>([]);
  const [statusMsg, setStatusMsg] = useState<string | null>(null);

  const handleGenerate = async () => {
    const token = window.sessionStorage.getItem('hu_dept_jwt');
    const resp = await fetch(`${process.env.NEXT_PUBLIC_API_URL}/api/v1/examinations/auto-generate`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` },
      body: JSON.stringify({
        department_id: 'dept-cs',
        academic_year_id: 'ay-2026',
        semester_id: 'sem-2026-1',
        exam_dates: dates,
        time_slots: DEFAULT_SLOTS.filter((s) => selectedSlots.includes(s.id)),
        selected_room_ids: [],
        candidates: [],
        timezone: 'Africa/Addis_Ababa',
      }),
    });
    const data = await resp.json();
    setGenerated(data.assignments ?? []);
    setStatusMsg(`Generated ${(data.assignments ?? []).length} conflict-free exams.`);
  };

  const handlePublish = async () => {
    const token = window.sessionStorage.getItem('hu_dept_jwt');
    await fetch(`${process.env.NEXT_PUBLIC_API_URL}/api/v1/examinations/auto-publish`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` },
      body: JSON.stringify({ department_id: 'dept-cs', publish_immediately: true, examinations: generated }),
    });
    setStatusMsg('Official examination timetable published to students and supervisors.');
  };

  return (
    <div className="mx-auto max-w-6xl space-y-6 p-6">
      <div className="flex items-center justify-between rounded-2xl border border-slate-200 bg-white p-5">
        <div>
          <p className="text-xs font-semibold uppercase text-[#0A2472]">
            Examination Scheduling / Automatic Schedule Generator
          </p>
          <h1 className="text-lg font-bold text-slate-900">
            Harambee University · Automatic Examination Timetable Generator
          </h1>
        </div>
        <button
          onClick={handleGenerate}
          className="inline-flex items-center gap-2 rounded-xl bg-[#0A2472] px-4 py-2 text-xs font-semibold text-white"
        >
          <Sparkles className="h-4 w-4 text-[#F5C400]" />
          Generate Examination Timetable
        </button>
      </div>
      {statusMsg && <p className="rounded-xl border border-emerald-200 bg-emerald-50 p-3 text-xs">{statusMsg}</p>}
      <div className="rounded-2xl border border-slate-200 bg-white p-5 space-y-3">
        <p className="text-xs font-semibold text-slate-800">Time Slots (Africa/Addis_Ababa · 24h)</p>
        {DEFAULT_SLOTS.map((s) => (
          <label key={s.id} className="flex items-center gap-2 text-xs">
            <input
              type="checkbox"
              checked={selectedSlots.includes(s.id)}
              onChange={() =>
                setSelectedSlots((prev) =>
                  prev.includes(s.id) ? prev.filter((id) => id !== s.id) : [...prev, s.id]
                )
              }
            />
            {s.label} ({s.start_time} - {s.end_time})
          </label>
        ))}
        {generated.length > 0 && (
          <button
            onClick={handlePublish}
            className="inline-flex items-center gap-2 rounded-xl bg-[#0A2472] px-4 py-2 text-xs font-semibold text-white"
          >
            <Send className="h-4 w-4 text-[#F5C400]" />
            Publish Examination Timetable
          </button>
        )}
      </div>
    </div>
  );
}
