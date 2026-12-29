const normalize = (text: string) => text.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase()

/** Busca sem diferenciar acentos nem maiúsculas. */
export const matches = (name: string, query: string): boolean => normalize(name).includes(normalize(query.trim()))
