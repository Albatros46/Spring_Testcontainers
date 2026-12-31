package io.github.albatros46.loans.web;

import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;

public record LendBookRequest(
  @NotBlank @Email @Size(max = 255) String memberEmail) {}
