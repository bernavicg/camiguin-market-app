export class ApiError extends Error {
  constructor(status, message) {
    super(message);
    this.name = 'ApiError';
    this.status = status;
  }
}

export const badRequest = (message) => {
  throw new ApiError(400, message);
};

export const forbidden = (message = 'forbidden') => {
  throw new ApiError(403, message);
};

export const notFound = (what) => {
  throw new ApiError(404, `${what}_not_found`);
};

export const conflict = (message) => {
  throw new ApiError(409, message);
};
