import { PeerMark, TextLink } from './Types';
import { ContextInput } from './Tutor';

// A draft lives only on its own navigation stack entry. Keep references to the
// question and attachment, never prepared requests, model credentials or images.
export interface TutorForm {
  input: ContextInput;
  originalAnswer: string;
  reading: boolean;
  expanded: boolean;
  limit: number;
}

export interface SourcePick { id: string; offset: number; }

// Navigation only. Hold compact locations, never embeddings, passages, endpoints or request bodies.
export interface SearchReference { id: string; offset: number; lexical: boolean; similarity: number; }
export interface SearchMemory { results: SearchReference[]; page: number; reading: string; }

export interface AdviceMemory {
  topic: string;
  version: string;
  day: string;
  metrics: string;
  action: string;
  style: string;
  reason: string;
  verify: string;
  model: string;
  saved: string;
}

export interface JobForm {
  support?: TextLink;
  drill?: string;
  offsets?: number[];
  example?: string;
  lesson?: string;
  writingStep?: string;
  todayOnly?: boolean;
  linkedSources?: boolean;
  useReasons?: boolean;
  planPapers?: string[];
  planSources?: string[];
  planStep?: number;
  focusIndex?: number;
  clarifyAt?: number;
  replies?: string[];
  instructions: string;
  personalized: boolean;
  citation: string;
  selected: string[];
  countText: string;
  level: string;
  kinds: string[];
  paperName: string;
  batchSize: string;
  targetMode: string;
}

export interface LessonForm {
  support?: TextLink;
  peer?: PeerMark[];
  reviewing?: boolean;
  revisedIntro?: string;
  revisedOrigin?: string;
  offset?: number;
  example?: string;
  resume?: string;
  previous?: string;
  reason?: string;
  trial?: boolean;
  saved?: string;
  unit: string;
  citation: string;
  topic: string;
  baseline: string;
  style: string;
}

export interface AIForm {
  addingSupport?: boolean;
  advice?: AdviceMemory;
  picks?: SourcePick[];
  selections?: SourcePick[];
  search?: SearchMemory;
  listing?: string;
  mode?: string;
  lesson?: LessonForm;
  buildSection?: string;
  pendingKind?: string;
  gapsOnly?: boolean;
  coverageTopic?: string;
  tutor?: TutorForm;
  job?: JobForm;
  query?: string;
  shown?: number;
}
