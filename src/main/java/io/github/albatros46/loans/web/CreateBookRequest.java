package io.github.albatros46.loans.web;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;

public record CreateBookRequest(
  @NotBlank @Size(max = 20) String isbn,
  @NotBlank @Size(max = 255) String title,
  @NotBlank @Size(max = 255) String author) {}
